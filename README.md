# CI/CD to ECS with GitHub OIDC

> **Loom walkthrough:** _link coming soon_

Every pull request to Lakeview's patient portal is tested, built and scanned with no cloud access. Merges to `main` deploy to ECS Fargate after an approval, using AWS credentials that last one hour and are issued only to this repo's approved environment. There are no AWS keys stored anywhere.

## What this proves

| Skill | Evidence |
| --- | --- |
| Keyless CI/CD | GitHub OIDC provider and a role trusted only for `repo:…:environment:dev` ([`infra/main.tf`](infra/main.tf)) |
| Least privilege for pipelines | Push to one ECR repo, update one ECS service, pass only its two roles |
| CI | Pytest, Docker build and Trivy scan on every PR ([`ci.yml`](.github/workflows/ci.yml)) |
| CD | Approval gate, image tagged by commit, task definition rendered from the live one, wait for healthy, smoke test ([`deploy.yml`](.github/workflows/deploy.yml)) |
| Safe releases | Circuit breaker rollback tested with a deliberately broken release |
| Containers | Non root image on port 8080, immutable tags, scan on push |
| Secure app code | DB password from Secrets Manager at runtime; errors never leak connection details |

## Flow

```
PR ──▶ ci: pytest → docker build → Trivy (no AWS access)
merge to main ──▶ deploy (waits for approval in "dev")
      └─ OIDC token ──▶ STS ──▶ 1 hour role ──▶ ECR push ──▶ ECS deploy ──▶ smoke test
```

## Results

| Test | Expected | Result |
| --- | --- | --- |
| PR checks | Tests, build and scan pass with no AWS access | _pending_ |
| Approved deploy | New commit SHA served at `/`, database connected at `/db` | _pending_ |
| Audit | AssumeRoleWithWebIdentity in CloudTrail names the repo | _pending_ |
| Bad release | Circuit breaker rolls back, site stays up, job fails | _pending_ |
| Wrong branch | Deploy from a feature branch is blocked | _pending_ |

## Engineering standards

- **Every push:** format and validate checks, tests, and a Trivy scan for misconfigurations and committed secrets, published to the repo's Security tab.
- **Dependabot** opens weekly pull requests to keep GitHub Actions, Terraform providers, packages and base images current.
- **Changes go through pull requests** with a template (what and why, testing, risk and rollback, security impact) and a CODEOWNERS review.

## Run it

See [LAB-GUIDE.md](LAB-GUIDE.md). Deploys into the service built by [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform).
