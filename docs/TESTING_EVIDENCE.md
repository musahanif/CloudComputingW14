# Testing Evidence

> Environment: AWS Learner Lab, us-east-1 · EC2 `ticketing-server` (t3.micro, Amazon Linux 2023) · public IP `<fill in>`
> Date tested: `<fill in>` · Image: `<account>.dkr.ecr.us-east-1.amazonaws.com/sports-ticketing-api:<tag>`

Raw logs from the test scripts are in [`docs/evidence/`](evidence/). Screenshots are in [`docs/screenshots/`](screenshots/).
**Before taking screenshots, check that no API key, password or AWS credential is visible.**

## Summary

| # | Test | Expected | Result | Evidence |
|---|---|---|---|---|
| 1 | Functional CRUD + purchase | all `[PASS]` | ☐ 11/11 | `evidence/01-api-functional-*.log`, `screenshots/03-swagger-*.png` |
| 2 | Data persistence (restart, recreate) | ticket still exists | ☐ | `evidence/02-data-persistence-*.log` |
| 3 | Persistence after EC2 reboot | stack self-starts, ticket exists | ☐ | `evidence/04-after-ec2-reboot-*.log` |
| 4 | Security (auth, validation, injection, ports) | all `[PASS]` | ☐ | `evidence/03-security-*.log` (run from laptop) |
| 5 | Failure/recovery: API crash | auto-restart, data intact | ☐ recovered in __ s | `evidence/05-failure-recovery-*.log` |
| 6 | Failure/recovery: DB outage | 503 while down, full recovery | ☐ recovered in __ s | `evidence/05-failure-recovery-*.log` |

## Screenshots to capture (save into `docs/screenshots/`)

**AWS Console**
1. `01-ec2-instance.png`: EC2 instance *Running*, 2/2 checks passed, IAM role `LabInstanceProfile` visible
2. `02-security-group.png`: `ticketing-sg` inbound rules (80 anywhere, 22 my IP)
3. `03-ecr-repo.png`: ECR repository with the pushed image tags (and scan result if shown)
4. `04-ebs-volume.png`: the instance's EBS volume (optional)

**Application**
5. `05-swagger-docs.png`: `http://<IP>/docs` showing all endpoints
6. `06-swagger-create.png` / `07-swagger-purchase.png` / `08-swagger-409.png`: a create, a purchase, and the double-purchase 409
7. `09-docker-compose-ps.png`: terminal output of `docker compose ps` (both containers *healthy*)
8. `10-test-api-result.png`: the end of `test-api.sh` showing `RESULT: 11 passed, 0 failed`
9. `11-persistence-result.png`, `12-security-result.png` (from laptop), `13-failure-recovery-result.png`, `14-after-reboot.png`
10. `15-docker-logs.png`: `docker logs ticketing-api --tail 30` around the crash/recovery

## Copying the logs off the server
From your laptop:
```bash
scp -i labsuser.pem "ec2-user@<IP>:~/sports-ticketing-aws/evidence/*.log" docs/evidence/
git add docs/evidence docs/screenshots && git commit -m "Add testing evidence" && git push
```

## Notes / observations
- (Write 2–3 sentences per test: what you saw, any timing, anything that surprised you.)
