# Testing Evidence

> **Environment:** AWS Academy Learner Lab · us-east-1 · EC2 `i-02ad047f6aa025577` (`ticketing-server`, t3.micro, Amazon Linux 2023)
> Public IP `54.198.254.197` · Security group `ticketing-sg` · IAM role `LabRole` (via `LabInstanceProfile`)
> **Date tested:** 11 Dec 2026 (13:10–14:17 UTC) · Containers: `ticketing-api` (FastAPI) + `ticketing-db` (PostgreSQL 16)

Raw logs from the test scripts are in [`docs/evidence/`](evidence/), and screenshots are in [`docs/screenshots/`](screenshots/).
No API key, database password or AWS credential appears in any log or screenshot.

## Summary

| # | Test | Script | Result | Evidence |
|---|---|---|---|---|
| 1 | Functional: CRUD + purchase business rules | `test-api.sh` | ✅ **11 / 11 passed** | [log](evidence/01-api-functional-20261211-131053.log) |
| 2 | Data persistence: restarts and full container recreation | `test-persistence.sh` | ✅ **4 / 4 passed** | [log](evidence/02-data-persistence-20261211-131053.log) |
| 3 | Security: auth, validation, injection, exposure, host hardening | `test-security.sh` | ✅ **18 / 18 passed** | [log](evidence/03-security-20261211-131110.log) |
| 4 | Persistence after a full EC2 reboot | `verify-ticket.sh` | ✅ **2 / 2 passed** | [log](evidence/04-after-ec2-reboot-20261211-141656.log), [screenshot](screenshots/08-after-ec2-reboot.jpg) |
| 5 | Failure / recovery: API crash, then DB outage | `test-failure-recovery.sh` | ✅ **5 / 5 passed**. API back in ~3 s, DB back in ~1 s | [log](evidence/05-failure-recovery-20261211-131110.log) |

**Total: 40 / 40 checks passed.**

![Test results](screenshots/07-test-results-summary.png)

---

## 1. Functional testing (API responses)

`test-api.sh` calls every endpoint through the public port-80 path and checks the HTTP status of each call.

| Step | Request | Expected | Got |
|---|---|---|---|
| Health | `GET /health` | 200, `database: up` | 200 ✅ |
| Root | `GET /` | 200 | 200 ✅ |
| Create | `POST /tickets` (Bangkok United vs Buriram United, seat A-12-7, 850 THB) | 201 | 201 ✅ |
| Read one | `GET /tickets/{id}` | 200 | 200 ✅ |
| List + filter | `GET /tickets?sport=football&limit=5` | 200 | 200 ✅ |
| Update | `PUT /tickets/{id}` `{"price": 990.50}` | 200 | 200 ✅ |
| Purchase | `POST /tickets/{id}/purchase` | 200, status `SOLD` | 200 ✅ |
| Double purchase | same seat again | **409** Conflict | 409 ✅ |
| Duplicate seat | create the same seat again | **409** Conflict | 409 ✅ |
| Delete | `DELETE /tickets/{id}` | 204 | 204 ✅ |
| Read deleted | `GET /tickets/{id}` | 404 | 404 ✅ |

The live Swagger UI at `http://54.198.254.197/docs`, and a real `GET /tickets` response from the deployed API:

![Swagger UI](screenshots/04-swagger-docs.jpg)
![GET /tickets 200](screenshots/05-swagger-get-tickets-200.jpg)

## 2. Data persistence

`test-persistence.sh` creates ticket **#17**, then:

1. `docker compose restart api`: the ticket is still there ✅
2. `docker compose restart db`: the ticket is still there ✅
3. `docker compose down` (both containers **deleted**), then `docker compose up -d`: the ticket is still there ✅
4. `psql` directly inside the DB container shows the row. The data lives in the named volume `sports-ticketing_pgdata` on the instance's EBS volume:

```
volume=sports-ticketing_pgdata mountpoint=/var/lib/docker/volumes/sports-ticketing_pgdata/_data
 id |       event_name       | section | seat_row | seat_number |  status
 17 | Persistence Test Match | P94653  | 1        |           1 | AVAILABLE
```

**EC2 reboot test:** reference ticket **#18**. Ran `sudo reboot` at 14:15 UTC. After reconnecting, without any manual action:
- Docker started at boot (`systemctl enable docker`).
- Both containers came back because of `restart: unless-stopped`.
- `/health` returned 200 with `database: up`, and ticket #18 was returned intact. ✅

![After reboot](screenshots/08-after-ec2-reboot.jpg)

## 3. Security testing

| Check | Result |
|---|---|
| `POST /tickets` without an API key → 401 | ✅ |
| `POST /tickets` with a wrong API key → 401 | ✅ |
| `DELETE /tickets/1` without an API key → 401 | ✅ |
| Public read `GET /tickets` still works (by design) → 200 | ✅ |
| Negative price → 422 | ✅ |
| Wrong type (`seat_number: "abc"`) → 422 | ✅ |
| Mass assignment (`"status": "SOLD"` on create) → 422 | ✅ |
| Invalid e-mail on purchase → 422 | ✅ |
| SQL injection `x' OR '1'='1` in `event` filter → 200 with 0 matches | ✅ |
| `'; DROP TABLE tickets;--` → harmless; table and DB still healthy | ✅ |
| Port 5432 (PostgreSQL) closed | ✅ |
| Port 8000 (container port) closed; only 80 is published | ✅ |
| Port 3306 closed | ✅ |
| API container runs as non-root (uid 10001) | ✅ |
| DB container publishes no port on the host | ✅ |
| `.env` (secrets) not tracked by git | ✅ |
| No AWS access keys in the repository | ✅ |
| Instance uses IAM role `LabRole` with temporary credentials; no keys on disk | ✅ |

**Network layer:** security group `ticketing-sg` allows only HTTP 80 from anywhere, plus SSH 22 from my IP and from the EC2 Instance Connect range (`18.206.107.24/29`). Everything else is denied.

![Security group](screenshots/02-security-group-rules.jpg)

> Note: the security script ran on the instance itself, so its port checks prove that Docker publishes nothing except port 80. The security group adds a second layer in front of that (screenshot above).

## 4. Failure / recovery testing

**Scenario 1: API process crash.** `sudo kill -9` was sent to the Uvicorn process.
- Docker saw the crash and restarted the container automatically (restart count 0 → 1).
- `/health` was 200 again after **~3 s**, and `started_at` changed, which proves it was a new process. ✅
- The reference ticket was intact. ✅

**Scenario 2: Database outage.** Ran `docker stop ticketing-db`.
- `/health` returned **503 `degraded`**, and the API process stayed up. ✅
- `GET /tickets/{id}` returned a clean **503** "Database temporarily unavailable, please retry", with no stack trace and no crash. ✅
- After `docker start ticketing-db`, the service was healthy again in **~1 s**. The connection pool reconnected (`pool_pre_ping`) and the data was intact. ✅

**Scenario 3: Whole-instance reboot.** See section 2: passed.

## 5. Deployment evidence

![EC2 instance](screenshots/01-ec2-instance.jpg)
![Deploy output](screenshots/06-deploy-compose-ps-seed.jpg)

### ECR limitation in this Learner Lab account
Creating the ECR repository failed for **both** the instance role and the console user, with this error:
`AccessDeniedException … not authorized to perform: ecr:CreateRepository … because no identity-based policy allows the ecr:CreateRepository action`.
Because of this, the image is built on the instance (`docker build`), and `deploy.sh` falls back to that automatically.
`scripts/build-and-push.sh` (create repo → login → build → push → deploy from ECR) is included and works unchanged in an account where ECR is permitted.

![ECR access denied](screenshots/03-ecr-access-denied.jpg)

## Observations
- Recovery is fast because the health checks and `restart: unless-stopped` handle process-level failures with no extra AWS services. The trade-off is that a single EC2 instance is still a single point of failure; ECS/Fargate across two AZs behind an ALB would remove it.
- Returning 503 instead of 500 when the database is down lets clients and load balancers retry correctly.
- The unique constraint on (event, date, section, row, seat) and `SELECT … FOR UPDATE` on purchase prevent double-selling a seat, as the 409 results show.
