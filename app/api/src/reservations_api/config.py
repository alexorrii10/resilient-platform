import os
from dataclasses import dataclass, field


def _float(name: str, default: float) -> float:
    return float(os.environ.get(name, default))


@dataclass(frozen=True)
class Settings:
    database_url: str = field(default_factory=lambda: os.environ["DATABASE_URL"], repr=False)
    # Any instance, replicas included. Reads fall back to it while the primary is unavailable.
    database_read_url: str = field(
        default_factory=lambda: os.environ.get("DATABASE_READ_URL", ""), repr=False
    )
    version: str = field(default_factory=lambda: os.environ.get("APP_VERSION", "dev"))
    pool_size: int = field(default_factory=lambda: int(os.environ.get("DB_POOL_SIZE", "10")))
    # How long a request waits for a free connection before failing fast with 503.
    pool_timeout: float = field(default_factory=lambda: _float("DB_POOL_TIMEOUT", 2))
    # Upper bound for the database part of one request, retries included.
    request_timeout: float = field(default_factory=lambda: _float("DB_REQUEST_TIMEOUT", 5))
    # Test-only: fraction of business requests answered with 500. Used to build the "bad
    # version" that the canary analysis has to reject.
    fault_error_rate: float = field(default_factory=lambda: _float("FAULT_ERROR_RATE", 0))
