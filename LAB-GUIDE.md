# Lab guide: CI/CD to ECS with GitHub OIDC (no stored keys)

**Scenario:** Lakeview's developers deploy by hand with an access key someone made two years ago. Security wants that key gone. You build a pipeline where every pull request is tested and scanned, `main` deploys only after an approval, and AWS credentials exist for one hour at a time, issued to this repo only.

**Three labs, 35 to 40 minutes each. Cost:** the platform from [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) runs about $0.12 an hour while it's up; ECR storage is pennies. Destroy the platform at the end of each session.

📸 = screenshot for the README. Redact account IDs.

## Before you start

- [ ] [aws-landing-zone](https://github.com/jasonroland-tech/aws-landing-zone) and [aws-app-platform](https://github.com/jasonroland-tech/aws-app-platform) finished (the platform can be destroyed; you'll bring it back in Part 2).
- [ ] `aws sso login --profile lakeview-dev && export AWS_PROFILE=lakeview-dev`
- [ ] Python 3.12 (`python3 --version`). Docker Desktop is optional; GitHub builds the image either way.

## Part 1: The app and the trust (35 min)

**1. Run the tests locally.**
```bash
cd app
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt
pytest -q                       # 5 passed
flask --app app run --port 8080 # open http://localhost:8080, then Ctrl+C
deactivate && cd ..
```
Read [`app.py`](app/app.py): `/db` connects with a password from an environment variable and never echoes connection errors, which can leak hostnames.

**2. Create the registry and the trust.**
```bash
cd infra
terraform init -backend-config="bucket=lakeview-tfstate-$(aws sts get-caller-identity --query Account --output text)"
terraform apply
```
**What you built:**
| Piece | Why |
| --- | --- |
| ECR repo, immutable tags, scan on push | A tag always means one exact image; vulnerabilities are flagged as images arrive |
| OIDC provider for GitHub | AWS trusts GitHub's signed identity tokens instead of a stored key |
| Role trust: `repo:jasonroland-tech/aws-cicd-oidc:environment:dev` | Only this repo, only a job in the approved `dev` environment. Forks and pull requests get nothing |
| Role permissions | Push to one ECR repo, update one ECS service, pass only its two roles. Nothing else |

📸 IAM > Roles > `github-deploy-patient-portal` > **Trust relationships**. This is the screenshot interviewers care about.

## Part 2: Pull request to production (40 min)

**3. Bring the platform back with the database.** In `aws-app-platform/envs/dev`:
```bash
terraform apply      # deploy_app = true, deploy_database = true in terraform.tfvars
terraform output app_url
```

**4. Configure the repo on GitHub.** Repo > Settings:
- **Environments** > New environment `dev` > **Required reviewers**: you. Deployment branches: **Selected branches**, `main` only.
- **Secrets and variables > Actions > Variables** (not secrets, none of this is secret):
  - `AWS_DEPLOY_ROLE_ARN` = `terraform output -raw deploy_role_arn`
  - `APP_URL` = the app URL from step 3

There are **no AWS secrets** in the repo settings. 📸 the empty Secrets tab.

**5. Open a pull request.**
```bash
git checkout -b welcome-message
```
Change `SERVICE = "lakeview-patient-portal"` in `app/app.py` to anything you like, update the matching test, commit, push, open a PR. The **ci** workflow runs tests, builds the image and scans it with Trivy. It has no AWS access at all. 📸 the green checks on the PR.

**6. Merge and approve.** Merging starts **deploy**, which pauses for your approval (📸 the "Review deployments" screen). Approve. The job:
1. gets 1 hour credentials through OIDC,
2. pushes the image tagged with the commit,
3. copies the live task definition (keeping Terraform's DB settings and secret),
4. swaps in the new image,
5. deploys, waits for healthy, and checks the site is serving the new commit.

Open `APP_URL/` (the version is your commit SHA) and `APP_URL/db` (`"database": "connected"`). 📸 both.

**7. Find the receipt.** CloudTrail > Event history > **AssumeRoleWithWebIdentity**. The event shows the GitHub repo and environment that asked for credentials. 📸

## Part 3: Break it on purpose (35 min)

**8. Ship a bad release.** In `app/Dockerfile`, change `0.0.0.0:8080` to `0.0.0.0:9090`, merge to main, approve.
The new tasks never pass health checks. ECS's **deployment circuit breaker** stops the rollout and **rolls back** to the last good version. The site stays up the whole time (run the curl loop from the platform lab to watch). The smoke test fails the job, because the live version isn't the new commit. 📸 the ECS service Events tab showing the rollback, and the red deploy job.

**9. Fix forward.** Revert the port, merge, approve. Green.

**10. Prove the trust is tight.** Run deploy from a branch (Actions > deploy > Run workflow > pick `welcome-message`). The environment's branch rule blocks it; and if it didn't, AWS would reject the token anyway, because the trust policy only accepts the `dev` environment.

**11. Clean up.** In `aws-app-platform/envs/dev`: `terraform destroy`. Keep `infra/` (ECR and the role cost nothing idle).

## Interview talking points

- **"How do you handle CI credentials?"** OIDC: no stored keys, 1 hour sessions, a trust policy scoped to one repo and one approved environment.
- **"What stops a bad deploy?"** Tests and an image scan on every PR, approval before prod, health checks, circuit breaker rollback, and a smoke test that checks the live version.
- **"Why copy the live task definition?"** Terraform owns the infrastructure settings (env vars, secrets, roles); the pipeline owns only the image. Neither overwrites the other.
