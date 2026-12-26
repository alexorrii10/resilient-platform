# Git server for the local environment: lets Argo CD work without publishing anything.
FROM alpine:3.23
RUN apk add --no-cache git git-daemon && adduser -D -u 10001 git && mkdir /repos && chown git /repos
USER 10001
CMD ["sh", "-c", "for r in platform security; do [ -d /repos/$r.git ] || git init -q --bare -b main /repos/$r.git; done; exec git daemon --reuseaddr --export-all --enable=receive-pack --base-path=/repos /repos"]
