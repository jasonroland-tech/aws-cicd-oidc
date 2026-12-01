# CI/CD to ECS with GitHub OIDC

> **Loom walkthrough:** _link coming soon_

**AWS Lab 3 of the Lakeview Health cloud engineering series.**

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
| Infrastructure pipeline | Terraform for the app platform runs from pull requests: a read only role posts the plan, an approved job applies with a scoped role, and dev tears itself down nightly ([`terraform-pipeline.yml`](https://github.com/jasonroland-tech/aws-app-platform/blob/main/.github/workflows/terraform-pipeline.yml), [`pipeline-roles.tf`](https://github.com/jasonroland-tech/aws-app-platform/blob/main/bootstrap/pipeline-roles.tf)) |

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
| Platform from the pipeline | Approved run builds the whole platform; PR plan shows 1 to change; nightly teardown destroys it | _pending_ |

## Engineering standards

- **Every push:** format and validate checks, tests, and a Trivy scan for misconfigurations and committed secrets, published to the repo's Security tab.
- **Dependabot** (paused until this project is built) will open grouped monthly pull requests to keep GitHub Actions, Terraform providers, packages and base images current.
- **Changes go through pull requests** with a template (what and why, testing, risk and rollback, security impact) and a CODEOWNERS review.

## Run it

See [LAB-GUIDE.md](LAB-GUIDE.md). Deploys into the service built by [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform).

---

## Lakeview Health cloud engineering series

| # | Project | Focus |
| --- | --- | --- |
| 1 | [aws-landing-zone](https://github.com/jasonroland-tech/aws-landing-zone) | Organizations, SCPs, org CloudTrail, Okta sign in |
| 2 | [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) | VPC, ECS Fargate, ALB with WAF, Multi AZ RDS |
| 3 | **aws-cicd-oidc** (this repo) | GitHub Actions to ECS with OIDC, no stored keys, then Terraform through a PR pipeline |
| 4 | [docker-kubernetes-lab](https://github.com/jasonroland-tech/docker-kubernetes-lab) | Docker, Kubernetes, Helm, then EKS |
| 5 | [aws-ssm-linux-ops](https://github.com/jasonroland-tech/aws-ssm-linux-ops) | Linux and Windows fleet ops with Systems Manager |
| 6 | [aws-observability-dr](https://github.com/jasonroland-tech/aws-observability-dr) | Alarms, backups, restore testing and a cost review |
| 7 | [aws-security-automation](https://github.com/jasonroland-tech/aws-security-automation) | GuardDuty, Security Hub, auto remediation, DynamoDB audit log |
| 8 | [aws-cloud-migration](https://github.com/jasonroland-tech/aws-cloud-migration) | Rehost an Azure VM with MGN, then make it highly available |

Identity and access management labs: see the [identity lab series](https://github.com/jasonroland-tech/active-directory-lab#lakeview-health-identity-lab-series).
