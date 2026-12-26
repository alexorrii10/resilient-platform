// 80 % reads, 15 % reservations, 5 % cancellations, at a constant arrival rate.
// k6 decides when requests start, so a slow API does not hide its own slowness by receiving less.
import http from 'k6/http'
import { check } from 'k6'
import { Counter, Rate, Trend } from 'k6/metrics'
import exec from 'k6/execution'

const API = __ENV.API || 'http://127.0.0.1:8080'
const RATE = Number(__ENV.RATE || 20)
const RUN = __ENV.RUN_ID || String(Date.now())
const STAGES = __ENV.STAGES // e.g. "50,100,200": looks for the limit, 30 s per step

export const options = {
  discardResponseBodies: false,
  scenarios: {
    traffic: STAGES
      ? {
          executor: 'ramping-arrival-rate', startRate: Number(STAGES.split(',')[0]), timeUnit: '1s',
          preAllocatedVUs: 50, maxVUs: 300,
          stages: STAGES.split(',').flatMap((t) => [{ target: Number(t), duration: '2s' }, { target: Number(t), duration: '28s' }]),
        }
      : { executor: 'constant-arrival-rate', rate: RATE, timeUnit: '1s', duration: __ENV.DURATION || '60s', preAllocatedVUs: 30, maxVUs: 200 },
  },
  thresholds: __ENV.NO_THRESHOLDS ? {} : { failed: ['rate<0.001'], 'latency{op:read}': ['p(95)<300'] },
}

const failed = new Rate('failed') // only 5xx and network errors: a 409 is a correct answer
const latency = new Trend('latency', true)
const confirmed = new Counter('confirmed')

const id = (group, n) => `00000000-0000-4000-${group}-${String(n).padStart(12, '0')}`
const rnd = (n) => Math.floor(Math.random() * n)
const mine = []

function track(op, res, expected) {
  failed.add(res.status === 0 || res.status >= 500, { op })
  latency.add(res.timings.duration, { op })
  check(res, { [`${op}: expected status`]: (r) => expected.includes(r.status) })
}

export default function () {
  const dice = Math.random()
  const day = new Date(Date.UTC(2027, 0, 1 + rnd(700)))
  if (dice < 0.4 || (dice < 0.8 && !mine.length)) {
    const q = `business_id=${id('8000', 1 + rnd(20))}&day=${day.toISOString().slice(0, 10)}`
    track('read', http.get(`${API}/availability?${q}`, { tags: { name: 'availability' } }), [200])
  } else if (dice < 0.8) {
    track('read', http.get(`${API}/reservations/${mine[rnd(mine.length)]}`, { tags: { name: 'reservation' } }), [200])
  } else if (dice < 0.95) {
    day.setUTCHours(9 + rnd(8), rnd(2) * 30)
    const body = JSON.stringify({
      resource_id: id('9000', 1 + rnd(100)), customer_name: `load ${RUN}`,
      starts_at: day.toISOString(), ends_at: new Date(day.getTime() + 30 * 60000).toISOString(),
    })
    const params = {
      headers: { 'Content-Type': 'application/json', 'Idempotency-Key': `${RUN}-${exec.scenario.iterationInTest}` },
      tags: { name: 'create' },
    }
    let res = http.post(`${API}/reservations`, body, params)
    track('create', res, [201, 409])
    // What a well-made client does: repeat with the same key when it does not know the outcome.
    for (let i = 0; i < 2 && (res.status === 0 || res.status >= 500); i++) res = http.post(`${API}/reservations`, body, params)
    if (res.status === 201) {
      const r = res.json()
      if (mine.length < 200) mine.push(r.id)
      confirmed.add(1)
      console.log(`CONFIRMED ${r.id}`) // tests/chaos/verify.sh compares these with the table
    }
  } else if (mine.length) {
    track('cancel', http.del(`${API}/reservations/${mine.splice(rnd(mine.length), 1)[0]}`, null, { tags: { name: 'cancel' } }), [204])
  }
}
