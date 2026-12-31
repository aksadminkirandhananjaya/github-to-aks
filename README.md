# GitHub to AKS: modern CI/CD on Azure

<img width="2560" height="1440" alt="image" src="https://github.com/user-attachments/assets/05f603e0-45f7-4de7-8d38-17ed18487d70" />


Push your code once. GitHub Actions tests it, builds a container image, stores it in Azure Container Registry (ACR) and rolls it out on Azure Kubernetes Service (AKS). No Azure password is stored in GitHub.

https://youtu.be/0hXRVBI5rQk

## Contents

- [How it works](#how-it-works)
- [What you need](#what-you-need)
- [Cost](#cost)
- [Run the lab](#run-the-lab)
- [How the login works](#how-the-login-works)
- [Project layout](#project-layout)
- [Each file explained](#each-file-explained)
- [If something fails](#if-something-fails)
- [Docs used](#docs-used)

## How it works

```mermaid
flowchart LR
    You[You] -->|git push| Repo[GitHub repo]
    Repo --> Test[1. Test]
    subgraph Actions[GitHub Actions]
        Test --> Build[2. Build image] --> Deploy[3. Deploy]
    end
    Build -->|push image| ACR[Azure Container Registry]
    Deploy -->|apply manifests| AKS[AKS cluster]
    ACR -->|pull image| AKS
    AKS --> Users[Users]
```

1. A push to `main` starts the pipeline.
2. The **test** job runs the app test. If it fails, nothing else runs.
3. The **build** job makes the image and pushes it to ACR. The tag is the Git commit SHA, so you always know which commit is running.
4. The **deploy** job applies the Kubernetes files and waits until the new pods are ready.

Terraform creates the Azure side: the resource group, registry, cluster, GitHub identity and permissions.

## What you need

- An Azure subscription where you can create resources and assign roles, such as Owner on a test subscription
- A GitHub account
- Azure CLI, Terraform 1.9 or newer, kubectl, kubelogin, Git and the GitHub CLI
- A Bash shell (macOS, Linux or WSL)

If you have the Azure CLI, this installs kubectl and kubelogin:

```bash
az aks install-cli
```

## Cost

The cluster runs two `Standard_D2alds_v7` nodes in East US. Each one costs about $0.095 an hour, so about $0.19 an hour for both (Azure Retail Prices, December 2026). The registry, load balancer, public IPs and disks are extra. Delete the lab the same day.

> [!NOTE]
> This VM size has 2 vCPUs and keeps the lab cheap. Microsoft asks for at least 4 vCPUs and 4 GB of memory on system node pools, so change `vm_size` in `infra/main.tf` for anything beyond a short lab.

## Run the lab

### 1. Get the code

```bash
git clone https://github.com/aksadminkirandhananjaya/github-to-aks.git
cd github-to-aks
rm -rf .git
chmod +x *.sh
```

Removing `.git` disconnects the folder from this repo. The setup script then creates your own `github-to-aks` repo and connects the folder to it.

### 2. Run the setup script

```bash
./prereqs.sh
```

It signs you in, creates storage for the Terraform state, creates an empty private GitHub repo, and writes two files for Terraform: `infra/backend.hcl` and `infra/terraform.tfvars`.

### 3. Build the Azure side

```bash
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
cd infra
terraform init -backend-config=backend.hcl
terraform plan -out=tfplan
terraform apply tfplan
cd ..
```

| Command | What it does |
| --- | --- |
| `export ARM_SUBSCRIPTION_ID` | Tells Terraform which subscription to use |
| `terraform init` | Downloads the Azure provider and connects to the state storage |
| `terraform plan -out=tfplan` | Shows what will be created and saves it |
| `terraform apply tfplan` | Builds exactly what the plan showed. The cluster takes several minutes |

### 4. Connect to the cluster

```bash
az aks get-credentials -g rg-orchard-demo-eus -n aks-orchard-demo-eus
kubelogin convert-kubeconfig -l azurecli
kubectl create namespace web
```

| Command | What it does |
| --- | --- |
| `az aks get-credentials` | Saves the cluster connection details on your computer |
| `kubelogin convert-kubeconfig` | Makes kubectl use your Azure CLI login |
| `kubectl create namespace web` | Creates the only namespace the pipeline can deploy to |

### 5. Fill in the GitHub settings

```bash
./github-settings.sh
```

This copies the Terraform outputs into your repo as secrets and variables. You don't type any IDs by hand.

### 6. Deploy

```bash
git add .
git commit -m "First deploy"
git push -u origin main
gh run watch
```

`gh run watch` follows the pipeline from the terminal. You can also open the Actions tab in GitHub.

### 7. Check it

```bash
kubectl get pods,service -n web
kubectl get deployment orchard-web -n web -o jsonpath='{.spec.template.spec.containers[0].image}'
```

Open the external IP in a browser. The commit number on the page matches the start of the image tag.

### 8. Break it on purpose, then roll back

In `k8s/deployment.yaml`, change the readiness probe path from `/healthz` to `/health`, then push:

```bash
git commit -am "Break the probe"
git push
kubectl get pods -n web
```

Test and build pass, but deploy fails because the new pod never becomes ready. The site stays up, because Kubernetes keeps the old pods until a new one is ready.

Roll back with Git:

```bash
git revert --no-edit HEAD
git push
gh run watch
```

### 9. Change the app

Change `TITLE` in `app/server.js`. The test looks for the same words, so change them in `app/server.test.js` too. Then push:

```bash
git commit -am "New heading"
git push
```

### 10. Clean up

```bash
./cleanup.sh
```

Type `yes` when Terraform asks. This deletes the Azure resources and the state storage. It doesn't delete your GitHub repo.

## How the login works

GitHub logs in to Azure with OpenID Connect (OIDC), so there is no client secret to store or renew.

1. The job asks GitHub for a signed token that says which repo and branch it is running from.
2. Microsoft Entra ID compares that token with a rule called a federated credential.
3. If the issuer, audience and subject all match, the job gets a short-lived Azure token.

GitHub repos created after 15 July 2026 use a new subject format that includes ID numbers:

```text
repo:<OWNER>@<OWNER_ID>/<REPO>@<REPO_ID>:ref:refs/heads/main
```

Guides written before that use a format without the IDs, and the login fails for new repos. `prereqs.sh` builds the new format for you.

## Project layout

```text
github-to-aks/
├── .github/
│   └── workflows/
│       ├── deploy.yml           # the pipeline: test, build, deploy
│       └── runner-check.yml     # optional check that a GitHub runner works
├── app/
│   ├── Dockerfile               # packs the app into an image
│   ├── server.js                # the web page and /healthz
│   └── server.test.js           # the test the pipeline runs
├── docs/
│   └── github-to-aks.png        # the picture at the top
├── infra/
│   ├── .terraform.lock.hcl      # exact provider version, written by Terraform
│   ├── versions.tf              # Terraform and provider versions, state backend
│   ├── variables.tf             # values you can change
│   ├── main.tf                  # resource group, registry, cluster
│   ├── identity.tf              # GitHub identity, login rule, permissions
│   └── outputs.tf               # names and IDs for the GitHub settings
├── k8s/
│   ├── deployment.yaml          # how the app runs
│   └── service.yaml             # the public address
├── prereqs.sh                   # run once before Terraform
├── github-settings.sh           # copies Terraform outputs into GitHub
├── cleanup.sh                   # deletes the lab
├── .gitignore                   # keeps state and your values out of Git
└── README.md
```

The setup script also creates `infra/backend.hcl` and `infra/terraform.tfvars` on your computer. Git ignores both.

## Each file explained

### `prereqs.sh`

Run this once, before Terraform.

| Part | What it does |
| --- | --- |
| `set -euo pipefail` | Stops the script when a command fails or a variable is missing |
| 1. Sign in | Signs you in to Azure and GitHub if needed |
| 2. Names | Adds digits worked out from your subscription ID, so the storage and registry names are unique |
| 3. `az provider register` | Turns on the Azure services the lab uses |
| 4. State storage | Creates the storage for the Terraform state and gives you access to it |
| 5. GitHub repo | Creates a private, empty repo and connects your folder to it |
| 6. Subject | Reads your owner and repo IDs from GitHub and builds the login subject |
| 7. Terraform files | Writes `backend.hcl` and `terraform.tfvars` |

<details>
<summary>Show the full file</summary>

```bash
#!/usr/bin/env bash
# Lab: two Standard_D2alds_v7 nodes in East US = 2 x $0.0952 = about $0.19 an hour,
# plus the registry, load balancer, public IPs and disks. Delete it the same day.
# Needs: Azure CLI, Terraform, kubectl, kubelogin, GitHub CLI, git,
# and an Azure role that can create resources AND assign roles (e.g. Owner).
# Run this from the root of your github-to-aks folder.
set -euo pipefail

# 1. Sign in
az account show >/dev/null 2>&1 || az login
gh auth status >/dev/null 2>&1 || gh auth login
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)

# 2. Names
LOC=eastus
STATE_RG=rg-tfstate-demo-eus
SUFFIX=$(echo -n "$ARM_SUBSCRIPTION_ID" | cksum | cut -c1-6)
STATE_SA=sttforchard$SUFFIX
ACR_NAME=acrorchard$SUFFIX

# 3. Turn on the Azure services this lab uses
for P in Microsoft.ContainerService Microsoft.ContainerRegistry Microsoft.ManagedIdentity Microsoft.Storage Microsoft.Network Microsoft.Compute; do
  az provider register --namespace "$P" --wait
done

# 4. Storage for the Terraform state
az group create --name $STATE_RG --location $LOC --tags env=demo owner=vcloudbitsbytes -o none
az storage account create --name $STATE_SA --resource-group $STATE_RG --location $LOC \
  --sku Standard_LRS --min-tls-version TLS1_2 --allow-blob-public-access false -o none
ME=$(az ad signed-in-user show --query id -o tsv)
SA_ID=$(az storage account show --name $STATE_SA --resource-group $STATE_RG --query id -o tsv)
az role assignment create --assignee-object-id "$ME" --assignee-principal-type User \
  --role "Storage Blob Data Contributor" --scope "$SA_ID" -o none
az storage container-rm create --name tfstate --storage-account $STATE_SA --resource-group $STATE_RG -o none

# 5. An empty GitHub repo (nothing is pushed yet)
git init -q -b main 2>/dev/null || true
gh repo view github-to-aks >/dev/null 2>&1 || gh repo create github-to-aks --private
git remote get-url origin >/dev/null 2>&1 || \
  git remote add origin "$(gh repo view github-to-aks --json url -q .url).git"

# 6. The subject GitHub will send, in the new format with IDs
OWNER=$(gh api user --jq .login)
SUBJECT=$(gh api "repos/$OWNER/github-to-aks" \
  --jq '"repo:\(.owner.login)@\(.owner.id)/\(.name)@\(.id):ref:refs/heads/main"')

# 7. Hand the values to Terraform
cat > infra/backend.hcl <<EOF
resource_group_name  = "$STATE_RG"
storage_account_name = "$STATE_SA"
container_name       = "tfstate"
key                  = "orchard-demo.tfstate"
use_azuread_auth     = true
EOF
cat > infra/terraform.tfvars <<EOF
acr_name       = "$ACR_NAME"
github_subject = "$SUBJECT"
EOF

echo "Done. Subject is: $SUBJECT"
```

</details>

### `infra/backend.hcl` and `infra/terraform.tfvars`

The setup script writes both files. They hold your own values, so keep them out of Git. They look like this:

```hcl
# infra/backend.hcl: where the Terraform state is kept
resource_group_name  = "rg-tfstate-demo-eus"
storage_account_name = "<YOUR_STORAGE_ACCOUNT>"
container_name       = "tfstate"
key                  = "orchard-demo.tfstate"
use_azuread_auth     = true
```

```hcl
# infra/terraform.tfvars: values for variables.tf
acr_name       = "<YOUR_REGISTRY_NAME>"
github_subject = "repo:<OWNER>@<OWNER_ID>/<REPO>@<REPO_ID>:ref:refs/heads/main"
```

`use_azuread_auth` makes Terraform sign in to the storage with your Azure login, so you don't need a storage key. Terraform loads `terraform.tfvars` on its own.

### `infra/versions.tf`

Sets the versions and where the state is kept.

| Part | What it does |
| --- | --- |
| `required_version` | Needs Terraform 1.9 or newer |
| `version = "~> 5.12"` | Accepts 5.12 and later 5.x releases of the Azure provider, but not 6.0 |
| `backend "azurerm" {}` | Keeps the state in Azure Storage. `backend.hcl` fills in the details |
| `features {}` | Required by the Azure provider, even when it is empty |

<details>
<summary>Show the full file</summary>

```hcl
terraform {
  required_version = ">= 1.9"

  required_providers {
    azurerm = {
      source  = "hashicorp/azurerm"
      version = "~> 5.12"
    }
  }

  # Values come from backend.hcl, written by the prereq script
  backend "azurerm" {}
}

provider "azurerm" {
  features {}
}
```

</details>

### `infra/variables.tf`

Lists the values you can change, and checks two of them before anything is built.

| Part | What it does |
| --- | --- |
| `location` | The Azure region. The default is East US |
| `acr_name` | The registry name: 5 to 50 lowercase letters and numbers |
| `github_subject` | The login subject. It must be for the `main` branch |

<details>
<summary>Show the full file</summary>

```hcl
variable "location" {
  type    = string
  default = "eastus"
}

variable "acr_name" {
  type        = string
  description = "Globally unique registry name"

  validation {
    condition     = can(regex("^[a-z0-9]{5,50}$", var.acr_name))
    error_message = "Use 5 to 50 lowercase letters and numbers."
  }
}

variable "github_subject" {
  type        = string
  description = "The exact sub claim GitHub sends for the main branch"

  validation {
    condition     = can(regex("^repo:.+:ref:refs/heads/main$", var.github_subject))
    error_message = "Must start with repo: and end with :ref:refs/heads/main"
  }
}
```

</details>

### `infra/main.tf`

Creates the resource group, the registry and the cluster.

| Part | What it does |
| --- | --- |
| `data "azurerm_client_config"` | Reads who is signed in |
| `locals` | Keeps the namespace name and tags in one place |
| `azurerm_container_registry` | Stores the images. Basic tier, with the shared admin login off |
| `kubernetes_version`, `sku_tier` | Kubernetes 1.36 on the free control plane |
| `local_account_disabled` | Turns off the shared admin login |
| `default_node_pool` | Two small machines. `max_surge` limits the extra nodes added during an upgrade |
| `node_provisioning_profile` | Required in version 5 of the provider. Manual means you choose the nodes |
| `azure_rbac_enabled` | Lets Azure roles control access inside Kubernetes |
| `network_profile` | Gives pods their own address range and uses Cilium for traffic and network rules |

<details>
<summary>Show the full file</summary>

```hcl
data "azurerm_client_config" "me" {}

locals {
  namespace = "web"
  tags = {
    env        = "demo"
    owner      = "vcloudbitsbytes"
    app        = "orchard"
    costCenter = "lab"
    managedBy  = "terraform"
  }
}

resource "azurerm_resource_group" "main" {
  name     = "rg-orchard-demo-eus"
  location = var.location
  tags     = local.tags
}

resource "azurerm_container_registry" "main" {
  name                = var.acr_name
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  sku                 = "Basic"
  admin_enabled       = false
  tags                = local.tags
}

resource "azurerm_kubernetes_cluster" "main" {
  name                   = "aks-orchard-demo-eus"
  resource_group_name    = azurerm_resource_group.main.name
  location               = azurerm_resource_group.main.location
  dns_prefix             = "orchard"
  kubernetes_version     = "1.36"
  sku_tier               = "Free"
  local_account_disabled = true
  tags                   = local.tags

  default_node_pool {
    name       = "system"
    vm_size    = "Standard_D2alds_v7"
    node_count = 2

    upgrade_settings {
      max_surge = "10%"
    }
  }

  # Required in version 5 of the Azure provider
  node_provisioning_profile {
    mode = "Manual"
  }

  identity {
    type = "SystemAssigned"
  }

  azure_active_directory_role_based_access_control {
    tenant_id          = data.azurerm_client_config.me.tenant_id
    azure_rbac_enabled = true
  }

  network_profile {
    network_plugin      = "azure"
    network_plugin_mode = "overlay"
    network_data_plane  = "cilium"
    network_policy      = "cilium"
  }
}
```

</details>

### `infra/identity.tf`

Controls who can do what. This is the main security file.

| Part | What it does |
| --- | --- |
| `azurerm_user_assigned_identity` | The account GitHub Actions uses. It has no password |
| `azurerm_federated_identity_credential` | Trusts a GitHub token only when the issuer, audience and subject all match |
| `github_push` | Lets GitHub push images to the registry |
| `github_kubeconfig` | Lets GitHub download the cluster connection file |
| `github_deploy` | Lets GitHub deploy, but only in the `web` namespace |
| `nodes_pull` | Lets the cluster nodes pull images |
| `me_admin` | Makes you the cluster admin |

<details>
<summary>Show the full file</summary>

```hcl
# The identity GitHub Actions logs in as. It has no password.
resource "azurerm_user_assigned_identity" "github" {
  name                = "id-github-orchard-demo-eus"
  resource_group_name = azurerm_resource_group.main.name
  location            = azurerm_resource_group.main.location
  tags                = local.tags
}

resource "azurerm_federated_identity_credential" "github_main" {
  name                      = "github-main"
  user_assigned_identity_id = azurerm_user_assigned_identity.github.id
  issuer                    = "https://token.actions.githubusercontent.com"
  audience                  = ["api://AzureADTokenExchange"]
  subject                   = var.github_subject
}

# 1. GitHub can push images
resource "azurerm_role_assignment" "github_push" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPush"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
}

# 2. GitHub can download the kubeconfig
resource "azurerm_role_assignment" "github_kubeconfig" {
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service Cluster User Role"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
}

# 3. GitHub can deploy, but only in the web namespace
resource "azurerm_role_assignment" "github_deploy" {
  scope                = "${azurerm_kubernetes_cluster.main.id}/namespaces/${local.namespace}"
  role_definition_name = "Azure Kubernetes Service RBAC Writer"
  principal_id         = azurerm_user_assigned_identity.github.principal_id
}

# The nodes can pull images
resource "azurerm_role_assignment" "nodes_pull" {
  scope                = azurerm_container_registry.main.id
  role_definition_name = "AcrPull"
  principal_id         = azurerm_kubernetes_cluster.main.kubelet_identity[0].object_id
}

# You are the cluster admin
resource "azurerm_role_assignment" "me_admin" {
  scope                = azurerm_kubernetes_cluster.main.id
  role_definition_name = "Azure Kubernetes Service RBAC Cluster Admin"
  principal_id         = data.azurerm_client_config.me.object_id
}
```

</details>

### `infra/outputs.tf`

Prints the names and IDs Terraform created. `github-settings.sh` reads them.

<details>
<summary>Show the full file</summary>

```hcl
output "resource_group" {
  value = azurerm_resource_group.main.name
}

output "cluster_name" {
  value = azurerm_kubernetes_cluster.main.name
}

output "acr_name" {
  value = azurerm_container_registry.main.name
}

output "acr_login_server" {
  value = azurerm_container_registry.main.login_server
}

output "client_id" {
  value = azurerm_user_assigned_identity.github.client_id
}

output "tenant_id" {
  value = data.azurerm_client_config.me.tenant_id
}

output "subscription_id" {
  value = data.azurerm_client_config.me.subscription_id
}
```

</details>

### `github-settings.sh`

Copies the Terraform outputs into your GitHub repo.

| Part | What it does |
| --- | --- |
| `out()` | Reads one Terraform output |
| `gh secret set` | Saves the client, tenant and subscription IDs. GitHub hides them in the logs |
| `gh variable set` | Saves the registry, resource group and cluster names |

<details>
<summary>Show the full file</summary>

```bash
#!/usr/bin/env bash
# Copies the Terraform outputs into the GitHub repo settings
set -euo pipefail
out() { terraform -chdir=infra output -raw "$1"; }

gh secret set AZURE_CLIENT_ID       --body "$(out client_id)"
gh secret set AZURE_TENANT_ID       --body "$(out tenant_id)"
gh secret set AZURE_SUBSCRIPTION_ID --body "$(out subscription_id)"

gh variable set ACR_NAME            --body "$(out acr_name)"
gh variable set ACR_LOGIN_SERVER    --body "$(out acr_login_server)"
gh variable set RESOURCE_GROUP      --body "$(out resource_group)"
gh variable set CLUSTER_NAME        --body "$(out cluster_name)"
```

</details>

### `app/server.js`

A tiny web server. It shows a title and the commit number, and answers `ok` on `/healthz` so Kubernetes can check it.

<details>
<summary>Show the full file</summary>

```javascript
const http = require("node:http");

const TITLE = "Fresh from the Orchard";
const COMMIT = process.env.COMMIT_SHA || "local";

const server = http.createServer((req, res) => {
    if (req.url === "/healthz") {
        res.writeHead(200, { "Content-Type": "text/plain" });
        return res.end("ok");
    }
    if (req.url !== "/") {
        res.writeHead(404, { "Content-Type": "text/plain" });
        return res.end("not found");
    }
    res.writeHead(200, { "Content-Type": "text/html" });
    res.end(`<h1>${TITLE}</h1><p>Commit: ${COMMIT.slice(0, 7)}</p>`);
});

if (require.main === module) {
    server.listen(8080, () => console.log("Listening on 8080"));
}

module.exports = server;
```

</details>

### `app/server.test.js`

A short test. It checks the page and the health address, and that a wrong address returns 404.

<details>
<summary>Show the full file</summary>

```javascript
const test = require("node:test");
const assert = require("node:assert");
const server = require("./server");

test("home page and health check return 200", async () => {
    await new Promise((resolve) => server.listen(0, resolve));
    const base = `http://127.0.0.1:${server.address().port}`;

    const home = await fetch(base);
    assert.strictEqual(home.status, 200);
    assert.match(await home.text(), /Fresh from the Orchard/);

    const health = await fetch(`${base}/healthz`);
    assert.strictEqual(health.status, 200);

    const missing = await fetch(`${base}/health`);
    assert.strictEqual(missing.status, 404);

    server.close();
});
```

</details>

### `app/Dockerfile`

Packs the app into a small Node image and runs it as a normal user, not root.

<details>
<summary>Show the full file</summary>

```dockerfile
FROM node:24-alpine
WORKDIR /app
COPY server.js .
ARG COMMIT_SHA=local
ENV COMMIT_SHA=$COMMIT_SHA
USER 1000
EXPOSE 8080
CMD ["node", "server.js"]
```

</details>

### `k8s/deployment.yaml`

Tells Kubernetes how to run the app and replace it safely.

| Part | What it does |
| --- | --- |
| `replicas: 2` | Keeps two pods running |
| `progressDeadlineSeconds: 90` | Marks a rollout as failed after 90 seconds without progress |
| `maxUnavailable: 0`, `maxSurge: 1` | Adds one new pod at a time, and keeps the old ones until it is ready |
| `image: IMAGE_PLACEHOLDER` | The pipeline swaps this for the real image name |
| `readinessProbe` | Sends users to a pod only after `/healthz` answers |
| `resources` | Asks for a little CPU and memory, and caps the memory |
| `securityContext` | Blocks root and removes extra privileges |

<details>
<summary>Show the full file</summary>

```yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: orchard-web
spec:
  replicas: 2
  progressDeadlineSeconds: 90
  strategy:
    type: RollingUpdate
    rollingUpdate:
      maxUnavailable: 0
      maxSurge: 1
  selector:
    matchLabels:
      app: orchard-web
  template:
    metadata:
      labels:
        app: orchard-web
    spec:
      securityContext:
        runAsNonRoot: true
        seccompProfile:
          type: RuntimeDefault
      containers:
        - name: web
          image: IMAGE_PLACEHOLDER
          ports:
            - containerPort: 8080
          readinessProbe:
            httpGet:
              path: /healthz
              port: 8080
            periodSeconds: 5
          resources:
            requests:
              cpu: 50m
              memory: 64Mi
            limits:
              memory: 128Mi
          securityContext:
            allowPrivilegeEscalation: false
            capabilities:
              drop: ["ALL"]
```

</details>

### `k8s/service.yaml`

Gives the app one public address.

| Part | What it does |
| --- | --- |
| `type: LoadBalancer` | Asks Azure for a public IP |
| `selector` | Sends traffic to the `orchard-web` pods |
| `port`, `targetPort` | Users connect on port 80, and the app listens on 8080 |

<details>
<summary>Show the full file</summary>

```yaml
apiVersion: v1
kind: Service
metadata:
  name: orchard-web
spec:
  type: LoadBalancer
  selector:
    app: orchard-web
  ports:
    - port: 80
      targetPort: 8080
```

</details>

### `.github/workflows/deploy.yml`

The pipeline.

| Part | What it does |
| --- | --- |
| `on` | Runs on a push to `main` when the app, manifests or this file change. You can also start it by hand |
| `concurrency` | Runs one deployment at a time |
| `IMAGE` | The full image name, with the commit SHA as the tag |
| `id-token: write` | Lets a job ask GitHub for the OIDC token. The Azure login fails without it |
| `azure/login` | Swaps the GitHub token for an Azure one |
| `az acr login`, `docker build`, `docker push` | Signs in to the registry, then builds and uploads the image |
| `use-kubelogin`, `aks-set-context` | Connects kubectl to the cluster |
| `kubectl rollout status` | Waits for the new pods, and fails the pipeline if they never become ready |

<details>
<summary>Show the full file</summary>

```yaml
name: build-and-deploy

on:
    push:
        branches: [main]
        paths:
            - "app/**"
            - "k8s/**"
            - ".github/workflows/deploy.yml"
    workflow_dispatch:

permissions:
    contents: read

concurrency:
    group: deploy-main
    cancel-in-progress: false

env:
    IMAGE: ${{ vars.ACR_LOGIN_SERVER }}/orchard-web:${{ github.sha }}

jobs:
    test:
        runs-on: ubuntu-latest
        steps:
            - uses: actions/checkout@v7
            - name: Run tests
              working-directory: app
              run: node --test

    build:
        needs: test
        runs-on: ubuntu-latest
        permissions:
            contents: read
            id-token: write
        steps:
            - uses: actions/checkout@v7
            - name: Log in to Azure
              uses: azure/login@v3
              with:
                  client-id: ${{ secrets.AZURE_CLIENT_ID }}
                  tenant-id: ${{ secrets.AZURE_TENANT_ID }}
                  subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
            - name: Build and push the image
              run: |
                  az acr login --name ${{ vars.ACR_NAME }}
                  docker build --build-arg COMMIT_SHA=${{ github.sha }} -t "$IMAGE" app
                  docker push "$IMAGE"

    deploy:
        needs: build
        runs-on: ubuntu-latest
        permissions:
            contents: read
            id-token: write
        steps:
            - uses: actions/checkout@v7
            - name: Log in to Azure
              uses: azure/login@v3
              with:
                  client-id: ${{ secrets.AZURE_CLIENT_ID }}
                  tenant-id: ${{ secrets.AZURE_TENANT_ID }}
                  subscription-id: ${{ secrets.AZURE_SUBSCRIPTION_ID }}
            - name: Install kubelogin
              uses: azure/use-kubelogin@v1.3
              with:
                  kubelogin-version: "v0.2.22"
            - name: Point kubectl at the cluster
              uses: azure/aks-set-context@v5
              with:
                  resource-group: ${{ vars.RESOURCE_GROUP }}
                  cluster-name: ${{ vars.CLUSTER_NAME }}
                  admin: "false"
                  use-kubelogin: "true"
            - name: Deploy and wait
              run: |
                  sed -i "s|IMAGE_PLACEHOLDER|$IMAGE|" k8s/deployment.yaml
                  kubectl apply -n web -f k8s/
                  kubectl rollout status deployment/orchard-web -n web --timeout=180s
```

</details>

### `.github/workflows/runner-check.yml`

An optional workflow you start by hand. It only confirms that a GitHub runner starts and has Node installed.

<details>
<summary>Show the full file</summary>

```yaml
name: Runner Check

on:
  workflow_dispatch:

jobs:
  test:
    runs-on: ubuntu-latest
    steps:
      - name: Verify runner
        run: |
          echo "GitHub runner is working"
          uname -a
          node --version
```

</details>

### `cleanup.sh`

Deletes the lab so it stops costing money. `terraform destroy` removes everything Terraform built, and `az group delete` removes the state storage.

<details>
<summary>Show the full file</summary>

```bash
#!/usr/bin/env bash
set -euo pipefail
export ARM_SUBSCRIPTION_ID=$(az account show --query id -o tsv)
terraform -chdir=infra destroy
az group delete --name rg-tfstate-demo-eus --yes --no-wait
```

</details>

### `.gitignore`

Keeps the Terraform state, saved plans and your own values out of Git.

<details>
<summary>Show the full file</summary>

```text
.terraform/
*.tfstate
*.tfstate.*
*.tfvars
backend.hcl
tfplan
node_modules/
```

</details>

## If something fails

| What you see | What to do |
| --- | --- |
| Azure login says no matching federated identity record was found | The subject doesn't match. Compare `github_subject` in `infra/terraform.tfvars` with the subject in the error |
| `403` or `Forbidden` right after `terraform apply` | New role assignments can take up to five minutes. Wait, then run the job again |
| The test job fails after you change the title | Change the words in `app/server.test.js` as well |
| `Too few blocks specified for "node_provisioning_profile"` | Version 5 of the Azure provider needs that block. Use the `main.tf` in this repo |
| The deploy job fails after about 90 seconds | The new pods aren't ready. Run `kubectl describe pods -n web` and check the readiness probe |

## Docs used

- [GitHub OIDC reference](https://docs.github.com/en/actions/reference/security/oidc)
- [New GitHub subject format in Microsoft Entra](https://learn.microsoft.com/en-us/entra/workload-id/workload-identities-github-immutable-subjects)
- [Deploy to AKS with GitHub Actions](https://learn.microsoft.com/en-us/azure/aks/kubernetes-action)
- [AKS system node pools](https://learn.microsoft.com/en-us/azure/aks/use-system-pools)
- [Azure roles for Kubernetes](https://learn.microsoft.com/en-us/azure/aks/manage-azure-rbac)
- [Kubeconfig access in AKS](https://learn.microsoft.com/en-us/azure/aks/control-kubeconfig-access)
