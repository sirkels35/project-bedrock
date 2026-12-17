# Project Bedrock: Online Boutique on Amazon EKS

InnovateMart's first production deployment: Google's **Online Boutique v0.10.7** (11 microservices) on
**Amazon EKS 1.37** in `us-east-1`, with the shopping cart on **ElastiCache for Redis**, images in **Amazon ECR**,
traffic through an **Application Load Balancer**, delivery by **GitHub Actions (OIDC)** and monitoring with
**kube-prometheus-stack**. All infrastructure is Terraform, and every AWS resource carries
`Project = barakat-2026-capstone` (set with `default_tags`).

| Item | Value |
|---|---|
| Student ID | `altsoebar0260145` |
| Store URL | http://k8s-onlinebo-boutique-acadca723c-487443658.us-east-1.elb.amazonaws.com |
| Region | `us-east-1` |
| Last updated | 17 December 2026 |
| EKS cluster | `project-bedrock-cluster` (1.37, STANDARD support, `API` auth mode) |

## Architecture

![Project Bedrock architecture](architecture.png)

| Layer | What runs there |
|---|---|
| Network | VPC `project-bedrock-vpc` (`10.0.0.0/16`): 2 public subnets (ALB, the single NAT gateway) and 2 private subnets (EKS nodes, ElastiCache) across `us-east-1a` and `us-east-1b`. Public subnets are tagged `kubernetes.io/role/elb=1`, private ones `kubernetes.io/role/internal-elb=1`. |
| Compute | EKS `project-bedrock-cluster` 1.37 with managed node group `bedrock-nodes` (3 × `t3.medium`, AL2023 x86_64, min 2 / desired 3 / max 3) in the private subnets. Add-ons: vpc-cni, coredns, kube-proxy, eks-pod-identity-agent. |
| Application | The 11 services installed with the app's own Helm chart (`./helm-chart`, unmodified) as release `onlineboutique` in namespace `online-boutique`. |
| Data | `cartservice` uses ElastiCache Redis `bedrock-cart-redis` (`cache.t4g.micro`, 1 node, transit encryption off) instead of the in-cluster `redis-cart` pod. The connection string lives in Secrets Manager `project-bedrock/cart-redis` and is read at deploy time, never stored in Git. |
| Images | 11 ECR repositories `project-bedrock/<service>` (scan on push, keep the last 10 images), built for `linux/amd64` and tagged with the 40-character commit SHA. |
| Traffic | Internet → ALB (created by the AWS Load Balancer Controller from Ingress `boutique-ingress`) → `frontend` Service (target type `ip`). |
| Access | IAM user `bedrock-dev-view` with `ReadOnlyAccess` only, mapped into Kubernetes with an EKS access entry + `AmazonEKSViewPolicy` (cluster scope). No `aws-auth` ConfigMap edits. |
| Delivery | GitHub Actions with OIDC (role `bedrock-github-actions`, trust limited to this repo): `terraform.yml` for infrastructure, `deploy.yml` for build and deploy. No AWS keys are stored anywhere. |
| Monitoring | kube-prometheus-stack (release `kps`, namespace `monitoring`) with Prometheus and Grafana, plus EKS control-plane logs (`api`, `audit`, `authenticator`) in CloudWatch. |

Credentials for the Load Balancer Controller come from **EKS Pod Identity** (association for
`kube-system/aws-load-balancer-controller` → role `bedrock-lbc`), so its service account has no IAM annotation.

## Prerequisites

- **Tools:** Git, Docker (Docker Desktop on Windows/macOS with ≥ 4 CPUs, 8 GB RAM, 20 GB disk), Terraform ≥ 1.11
  (built with 1.17.2), AWS CLI v2, kubectl, Helm 3 and jq.
- **AWS account:** your own account, root MFA on, working as an IAM user (never root). If the account is in an
  AWS Organization, make sure no SCP blocks `us-east-1` or the services used (S3, EC2, EKS, ECR, ElastiCache,
  Secrets Manager, IAM, Budgets).
- **EC2 quota:** at least 6 vCPUs of On-Demand Standard instances (quota code `L-1216C47A`) for 3 × `t3.medium`.
  New accounts often start at 5. Request an increase in Service Quotas first.
- **Budget:** `bedrock-budget` ($20/month, email alert at 80% of actual spend) is managed in `terraform/budget.tf`.
  Activate the `Project` cost allocation tag in Billing so the tag filter counts spend.
- **State bucket:** the only resource created outside Terraform:

  ```bash
  B=bedrock-tfstate-altsoebar0260145
  aws s3api create-bucket --bucket $B --region us-east-1
  aws s3api put-bucket-versioning --bucket $B --versioning-configuration Status=Enabled
  aws s3api put-public-access-block --bucket $B --public-access-block-configuration \
    BlockPublicAcls=true,IgnorePublicAcls=true,BlockPublicPolicy=true,RestrictPublicBuckets=true
  ```

  `terraform/backend.tf` uses it with key `project-bedrock/terraform.tfstate`, `encrypt = true` and
  `use_lockfile = true` (S3-native locking, no DynamoDB table).

## Rehearsal on the AWS Emulator

Before touching the real account, the whole Terraform configuration is applied to the local AWS Emulator.

1. **Start the emulator** (Windows/macOS run it in Docker using the [`Dockerfile`](Dockerfile) in this repo):

   ```bash
   docker build -t aws-emulator .
   docker run --rm -d --name aws-emulator --memory=2g -p 127.0.0.1:9297:9297 \
     -e HOME="$HOME" -v "$HOME/.aws/emulator:$HOME/.aws/emulator" \
     aws-emulator -p 9297 --telemetry off
   ```

2. **Point the shell at it** (real credentials are unset so nothing reaches AWS):

   ```bash
   unset AWS_ACCESS_KEY_ID AWS_SECRET_ACCESS_KEY AWS_SESSION_TOKEN AWS_PROFILE
   export AWS_ENDPOINT_URL=https://127.0.0.1:9297
   export AWS_SHARED_CREDENTIALS_FILE=~/.aws/emulator/9297/emulator_credentials
   export AWS_CONFIG_FILE=~/.aws/emulator/9297/config
   export AWS_CA_BUNDLE=~/.aws/emulator/9297/ca.pem
   export AWS_REGION=us-east-1 AWS_EC2_METADATA_DISABLED=true AWS_DISABLE_HOST_PREFIX_INJECTION=true
   aws sts get-caller-identity   # account 000000000000
   ```

3. **Emulator switch:** `variables.tf` declares `use_emulator` (bool, default `false`) and
   [`terraform/emulator.tfvars`](terraform/emulator.tfvars) sets it to `true`. In `providers.tf` a
   `dynamic "endpoints"` block points ec2, eks, ecr, elasticache, iam, secretsmanager and sts at
   `https://127.0.0.1:9297` and sets `custom_ca_bundle`, `shared_credentials_files` and the `skip_*` flags only
   when the switch is on (otherwise they are `null`, i.e. unset). The budget has
   `count = var.use_emulator ? 0 : 1` because the emulator does not cover AWS Budgets.

4. **Local state only:** `terraform/emulator_override.tf` (git-ignored, together with `emulator.tfstate*` and
   `.terraform-emulator/`) swaps the S3 backend for `backend "local" { path = "emulator.tfstate" }`.

5. **Apply twice:**

   ```bash
   cd terraform
   export TF_DATA_DIR=.terraform-emulator
   terraform init
   terraform apply -auto-approve -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-apply.txt
   terraform plan -var-file=emulator.tfvars -no-color | tee ../evidence/emulator-replan.txt
   ```

   Result: [`evidence/emulator-apply.txt`](evidence/emulator-apply.txt) ends with
   `Apply complete! Resources: 66 added` and [`evidence/emulator-replan.txt`](evidence/emulator-replan.txt)
   contains `No changes.` Lessons: no `port` on `aws_elasticache_cluster` (the emulator assigns a random port).
   Emulator state is lost when the container stops, so delete `emulator.tfstate` before the next rehearsal.
   Before running against real AWS, rename/move `emulator_override.tf` away (e.g. `emulator_override.tf.disabled`)
   so the S3 backend is used.

## Deploy

**1. Infrastructure** (first apply from a laptop, because it creates the GitHub OIDC role; later changes go through the pipeline):

```bash
cd terraform
terraform init            # S3 backend
terraform apply           # ~11-15 min
aws eks describe-cluster --name project-bedrock-cluster \
  --query 'cluster.[status,version,upgradePolicy.supportType]'   # ["ACTIVE","1.37","STANDARD"]
aws eks update-kubeconfig --name project-bedrock-cluster --region us-east-1
kubectl get nodes          # 3 nodes Ready
terraform plan             # No changes.
```

`bootstrap_cluster_creator_admin_permissions = true` gives the identity that runs the first apply cluster-admin.

**2. Images** (normally done by `deploy.yml`; by hand for the first deploy):

```bash
PREFIX=$(terraform -chdir=terraform output -raw ecr_repository_prefix)
TAG=$(git rev-parse HEAD)
aws ecr get-login-password | docker login --username AWS --password-stdin "${PREFIX%%/*}"
docker buildx build --platform linux/amd64 -t "$PREFIX/frontend:$TAG" --push src/frontend
# repeat for the other 10 services (cartservice's context is src/cartservice/src)
```

**3. AWS Load Balancer Controller** (chart 3.8.0, matching `terraform/lbc_iam_policy.json` from controller v3.8.0):

```bash
helm repo add eks https://aws.github.io/eks-charts
helm upgrade --install aws-load-balancer-controller eks/aws-load-balancer-controller --version 3.8.0 \
  -n kube-system --set clusterName=project-bedrock-cluster --set region=us-east-1 \
  --set vpcId=$(terraform -chdir=terraform output -raw vpc_id) \
  --set serviceAccount.create=true --set serviceAccount.name=aws-load-balancer-controller
```

**4. The shop** ([`helm/values-eks.yaml`](helm/values-eks.yaml) disables in-cluster Redis and the LoadBalancer Service;
the Redis endpoint, account ID and tag are passed with `--set`, never committed):

```bash
REDIS=$(aws secretsmanager get-secret-value --secret-id project-bedrock/cart-redis \
  --query SecretString --output text)
helm upgrade --install onlineboutique ./helm-chart \
  -n online-boutique --create-namespace \
  -f helm/values-eks.yaml \
  --set images.repository="$PREFIX" \
  --set images.tag="$TAG" \
  --set cartDatabase.connectionString="$REDIS" \
  --wait --timeout 10m
kubectl apply -f k8s/ingress.yaml
ALB=$(kubectl get ingress boutique-ingress -n online-boutique \
  -o jsonpath='{.status.loadBalancer.ingress[0].hostname}')
curl -s -o /dev/null -w '%{http_code}\n' "http://$ALB/_healthz"   # 200
```

**5. Monitoring:**

```bash
helm upgrade --install kps oci://ghcr.io/prometheus-community/charts/kube-prometheus-stack \
  -n monitoring --create-namespace -f monitoring/kps-values.yaml
kubectl port-forward -n monitoring svc/kps-grafana 3000:80
# Grafana -> "Kubernetes / Compute Resources / Namespace (Pods)" -> namespace online-boutique
```

[`monitoring/kps-values.yaml`](monitoring/kps-values.yaml) gives Grafana a 120 s liveness initial delay (it runs ~35 s of
migrations on first start) and a 512Mi memory limit. Evidence: [`evidence/grafana-boutique.png`](evidence/grafana-boutique.png).

**6. Developer access** (`bedrock-dev-view`): the user, its `ReadOnlyAccess` attachment and the EKS access entry
(`AmazonEKSViewPolicy`, cluster scope) are in Terraform. The console password and the single access key were created
by hand with the AWS CLI, so no secret is in Terraform state or Git. Verified: `get-secret-value` is denied,
`kubectl get pods -A` works, and `kubectl auth can-i` returns `no` for create deployments, delete pods and get secrets.

## Pipeline

Both workflows authenticate with **GitHub OIDC** (`permissions: id-token: write`,
`aws-actions/configure-aws-credentials` with `role-to-assume`). There are no AWS access keys in the workflows
or in repository secrets.

- **Role `bedrock-github-actions`** (in `terraform/iam.tf`) trusts only `token.actions.githubusercontent.com`
  with `aud = sts.amazonaws.com` and a `sub` limited to this repository. GitHub now sends the
  `sub` claim with immutable IDs (`repo:sirkels35@282937689/project-bedrock@1499385585:...`), so the trust
  policy accepts that form and the classic `repo:sirkels35/project-bedrock:*`; both match only this repo.
  The role has `AdministratorAccess` (allowed for the exam) and an EKS access entry with
  `AmazonEKSClusterAdminPolicy` so it can run Helm.
- **[`.github/workflows/terraform.yml`](.github/workflows/terraform.yml)**: runs on `pull_request` and on `push` to
  `main` for `terraform/**`.
  - Pull request: `terraform fmt -check`, `terraform validate`, `terraform plan`, then posts the plan as a PR comment whose
    first line is `### Terraform plan`.
  - Push to `main`: `terraform apply -auto-approve` in a job using the GitHub environment **`production`**, which has a
    required reviewer, so nothing is applied without approval.
- **[`.github/workflows/deploy.yml`](.github/workflows/deploy.yml)**: runs on `push` to `main` for `src/**`, `helm/**`,
  `k8s/**`, and on `workflow_dispatch`.
  1. `build`: a job matrix builds all 11 images in parallel for `linux/amd64` and pushes them to ECR tagged `${{ github.sha }}`.
  2. `deploy` (needs `build`): reads the Redis connection string from Secrets Manager, runs the exact
     `helm upgrade --install onlineboutique ...` command above with `TAG=${{ github.sha }}`, applies
     `k8s/ingress.yaml`, and fails the run unless `http://$ALB/_healthz` returns 200.

Evidence: PR #1 (changed `terraform/`) has the `### Terraform plan` comment, the `apply` run on `main` succeeded
in environment `production`, and the latest `deploy` run on `main` succeeded with all 11 pods running images tagged
with that run's commit SHA.

## Teardown

Run steps 1–3 at the end of every work session. Run step 4 only after the grade is published.
**Order matters:** if the Ingress is not deleted first, the ALB and its security groups stay behind and block VPC deletion.

1. **Delete the Ingress, then wait until the ALB is gone** (EC2 console → Load Balancers, or the command below):

   ```bash
   kubectl delete -f k8s/ingress.yaml
   aws elbv2 describe-load-balancers --query "LoadBalancers[?contains(LoadBalancerName,'onlinebo')].LoadBalancerName"   # wait for []
   ```

2. **Uninstall the Helm releases:**

   ```bash
   helm uninstall kps -n monitoring
   helm uninstall onlineboutique -n online-boutique
   helm uninstall aws-load-balancer-controller -n kube-system
   ```

3. **Destroy the infrastructure:**

   ```bash
   cd terraform && terraform destroy
   ```

4. **Final clean-up:** delete the access key of `bedrock-dev-view` if Terraform did not
   (`aws iam list-access-keys --user-name bedrock-dev-view`, then `aws iam delete-access-key ...`), then empty and
   delete the state bucket:

   ```bash
   aws s3api delete-objects --bucket bedrock-tfstate-altsoebar0260145 --delete "$(aws s3api list-object-versions \
     --bucket bedrock-tfstate-altsoebar0260145 --query '{Objects: Versions[].{Key:Key,VersionId:VersionId}}')"
   aws s3api delete-objects --bucket bedrock-tfstate-altsoebar0260145 --delete "$(aws s3api list-object-versions \
     --bucket bedrock-tfstate-altsoebar0260145 --query '{Objects: DeleteMarkers[].{Key:Key,VersionId:VersionId}}')"
   aws s3api delete-bucket --bucket bedrock-tfstate-altsoebar0260145
   ```

To bring the stack back: `terraform apply`, reinstall the Load Balancer Controller (Deploy step 3), run the
`deploy` workflow (Actions → deploy → Run workflow), reinstall `kps` (Deploy step 5), and re-apply
`bonus/networkpolicies.yaml`.

## Bonus

### BON-03 Self-healing

Tested on 17 December 2026 against the live stack. Full before/after pod and node lists, commands and timestamps
are in [`evidence/bonus-self-healing.txt`](evidence/bonus-self-healing.txt).

| Test | What was done | Recovery |
|---|---|---|
| 1. Pod failure | `kubectl delete pod frontend-549dfd644-ncklr -n online-boutique` | The `frontend` Deployment's ReplicaSet created `frontend-549dfd644-vx9cg`; it was Ready and `/_healthz` returned 200 again after **33 s**. One health check failed during that window, because the shop has a single frontend replica. |
| 2. Node failure | `aws ec2 terminate-instances` on worker `ip-10-0-68-167.ec2.internal` (`i-064a7d9ebe6696d08`, us-east-1a), chosen as a node **not** running the frontend | The node left the cluster after **57 s**. The `bedrock-nodes` managed node group (desired 3) launched a replacement `ip-10-0-71-146.ec2.internal`, Ready after **79 s**. The evicted pods (cartservice, checkoutservice, productcatalogservice, shippingservice and Prometheus) were rescheduled on the surviving nodes, and all 11 deployments were fully ready after **107 s**. Every store health check during the node failure returned 200. |

After the test: 3/3 nodes Ready, 11/11 Boutique pods Running, all `monitoring` pods Running, node group `ACTIVE` (3 / min 2 / max 3),
the Load Balancer Controller at 2/2, and a full checkout through the ALB returned "Your order is complete!".
No manual action was needed: Kubernetes ReplicaSets replace lost pods, and the EKS managed node group (an Auto Scaling group)
replaces lost instances.

### BON-02 NetworkPolicies

**1. Enable enforcement.** In [`terraform/eks.tf`](terraform/eks.tf) the `vpc-cni` add-on has
`configuration_values = jsonencode({ enableNetworkPolicy = "true" })`. This change went through the pipeline
(PR #2 → `### Terraform plan` comment → merge → `apply` approved in `production`). Every `aws-node` pod now runs the
`aws-eks-nodeagent` container, which enforces NetworkPolicies with eBPF.

**2. Policies.** [`bonus/networkpolicies.yaml`](bonus/networkpolicies.yaml) puts a `default-deny-ingress` policy on every pod
in `online-boutique`, then one allow policy per service that admits only the callers and port the app uses
(from the `*_SERVICE_ADDR` settings in the chart):

| Service (port) | Allowed callers |
|---|---|
| frontend (8080) | ALB (public subnets `10.0.0.0/20`, `10.0.16.0/20`), loadgenerator |
| adservice (9555) | frontend |
| cartservice (7070) | frontend, checkoutservice |
| checkoutservice (5050) | frontend |
| currencyservice (7000) | frontend, checkoutservice |
| emailservice (8080) | checkoutservice |
| paymentservice (50051) | checkoutservice |
| productcatalogservice (3550) | frontend, checkoutservice, recommendationservice |
| recommendationservice (8080) | frontend |
| shippingservice (50051) | frontend, checkoutservice |
| loadgenerator | nobody (default deny) |

Egress is left open, because pods need DNS, ElastiCache (`cartservice` → Redis :6379) and AWS endpoints.

```bash
kubectl apply -f bonus/networkpolicies.yaml     # apply (re-apply after rebuilding the stack)
kubectl delete -f bonus/networkpolicies.yaml    # remove
```

**3. Proof** (full log: [`evidence/bonus-networkpolicies.txt`](evidence/bonus-networkpolicies.txt)):

| Call | Before | After |
|---|---|---|
| test pod `np-test` → productcatalogservice:3550 | OPEN | **BLOCKED (timeout)** |
| test pod `np-test` → paymentservice:50051 | OPEN | **BLOCKED (timeout)** |
| loadgenerator → cartservice:7070 | OPEN | **BLOCKED (timeout)** |
| loadgenerator → frontend:80 | OPEN | OPEN (allowed) |
| ALB → `/_healthz` | 200 | 200 |
| **APP-05 end to end** through the ALB | 9 products, item in cart, order complete | **9 products, item in cart, "Your order is complete!"** |

After 90 s with the policies in place, all 11 pods are still `1/1 Running` with no new restarts,
so kubelet liveness and readiness probes are not affected.
