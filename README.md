# Modular Azure Container Apps platform

> **Demo repo.** The GitHub Actions pipeline here deploys only `apps/sample-web` to `dev` (resource group `rg-sample-web-dev`).
> First-time Azure and GitHub setup: see [SETUP.md](SETUP.md).

One set of Bicep templates and one deploy script, driven by a small parameter file per app per environment.
Each app turns on only the components it needs. The same script runs from **GitHub Actions** or **Azure DevOps**.

## What gets deployed

| Component | Flag | What you get | How the app connects (no keys) |
|---|---|---|---|
| Log Analytics + App Insights | always | Logs for the environment, workspace-based App Insights | `APPLICATIONINSIGHTS_CONNECTION_STRING` |
| Managed identity | always | One user-assigned identity shared by the app's container apps | `AZURE_CLIENT_ID` (for `DefaultAzureCredential`) |
| Container Registry | always | ACR, admin user off, AcrPull for the identity | Pulls by identity |
| Key Vault | always | RBAC-mode vault for third-party secrets | `AZURE_KEY_VAULT_URI`, Key Vault Secrets User |
| Container Apps environment | always | Workload-profiles environment (Consumption) | |
| **Frontend** container app | always | Public HTTPS ingress | |
| **Backend API** container app | `enableBackendApi` | Internal-only ingress (public only when APIM is on) | Frontend gets `BACKEND_API_URL` |
| **Storage Account v2** | `enableStorage` | Shared-key access off, optional blob containers | `AZURE_STORAGE_BLOB_ENDPOINT`, `AZURE_STORAGE_QUEUE_ENDPOINT`; Blob + Queue Data Contributor |
| **PostgreSQL Flexible Server** | `enablePostgres` | Entra-only auth (passwords off), one database | `PGHOST`, `PGDATABASE`, `PGUSER`, `PGSSLMODE`; identity is Entra admin |
| **Cosmos DB (NoSQL)** | `enableCosmos` | Serverless by default, key auth off, containers | `AZURE_COSMOS_ENDPOINT`, `AZURE_COSMOS_DATABASE`; Built-in Data Contributor |
| **Service Bus** | `enableServiceBus` | Namespace, queues, topics + subscriptions, SAS off | `AZURE_SERVICEBUS_FULLY_QUALIFIED_NAMESPACE`; Data Sender + Receiver |
| **API Management** | `enableApim` (needs backend) | APIM with a pass-through `/api/*` API to the backend, App Insights logger | Clients call `apimApiUrl` with a subscription key |
| **Foundry** | `enableFoundry` | Foundry resource (AIServices) + project, optional model deployments, AcrPull for the project (hosted agents) | `AZURE_AI_PROJECT_ENDPOINT`, `AZURE_OPENAI_ENDPOINT`; Foundry User role |

Data settings go to the backend when there is one, otherwise straight to the frontend.

## Layout

```
infra/
  main.bicep                 composition + feature flags
  modules/*.bicep            one module per component
apps/
  <app>/                     one folder per app (folder name = app id used in rg-<app>-<env>)
    dev.bicepparam           flags + options for dev
    prod.bicepparam          (optional) flags + options for prod
    frontend/Dockerfile      (optional) built and deployed if present
    backend/Dockerfile       (optional) built and deployed if present and backend is enabled
scripts/deploy.sh            provision -> az acr build -> roll out new revision
.github/workflows/           deploy.yml (matrix over apps, dev -> prod) + deploy-app.yml (reusable)
pipelines/                   azure-pipelines.yml + deploy-app.yml template (Azure DevOps)
bicepconfig.json             linter rules (recent API versions, no secrets in outputs)
```

Examples included:

* `apps/sample-web`: frontend only, with a tiny nginx Dockerfile so the pipeline has something real to ship.
* `apps/shop-api`: frontend + backend + PostgreSQL + Storage + Service Bus, API published through APIM.
* `apps/ai-assistant`: frontend + backend + Cosmos DB + Foundry project.

## Add a new app

1. `mkdir apps/myapp` and copy one of the example `dev.bicepparam` files.
2. Set `appName` (2-10 lowercase letters/numbers, used in resource names) and switch on the flags you need.
3. Add `frontend/Dockerfile` (and `backend/Dockerfile`). Set `frontendTargetPort` / `backendTargetPort` to the ports they listen on.
4. Add `prod.bicepparam` when it is ready for prod. Apps without a file for an environment are skipped there.

GitHub Actions picks up every folder under `apps/` automatically. In Azure DevOps, add the folder name to the `apps` parameter in `pipelines/azure-pipelines.yml`.

## How a deploy works (`scripts/deploy.sh`)

1. Creates `rg-<app>-<env>` (override with `RESOURCE_GROUP`). **Convention: one resource group per app per environment.**
2. Reads the images currently running and passes them to Bicep via `FRONTEND_IMAGE` / `BACKEND_IMAGE`
   (`readEnvironmentVariable()` in the `.bicepparam`), so re-provisioning never rolls an app back.
   On the very first deploy a public placeholder image (`mcr.microsoft.com/k8se/quickstart`) is used.
3. Runs the Bicep deployment.
4. For each component with a Dockerfile: `az acr build` (no Docker needed on the agent), tags `<app>/<web|api>:<commit sha>`,
   `az containerapp update --image`, and fixes the ingress port if it differs.
5. On pull requests it runs `az deployment group what-if` instead.

## One-time setup

### Azure identity for the pipeline (both CI systems)

Create an Entra app registration (or user-assigned identity) per environment and give it, on the subscription
(or on pre-created resource groups if you change the script to not create them):

* **Contributor**, to create resources, and
* **Role Based Access Control Administrator** (or User Access Administrator), because the templates create role assignments.
  Consider constraining it with a condition to the roles used here.

Use **workload identity federation (OIDC)**, so no client secret is stored.

### GitHub Actions

1. Add federated credentials to the app registration(s) with subjects `repo:<org>/<repo>:environment:dev` and
   `repo:<org>/<repo>:environment:prod`. The PR what-if job also runs in the `dev` environment, so it uses the dev credential.
2. Create GitHub environments `dev` and `prod`. Add required reviewers on `prod`.
3. In each environment add **variables** (not secrets; none of them is sensitive): `AZURE_CLIENT_ID`, `AZURE_TENANT_ID`,
   `AZURE_SUBSCRIPTION_ID`, `AZURE_LOCATION`.

### Azure DevOps

1. Create Azure Resource Manager service connections `sc-azure-dev` and `sc-azure-prod` using workload identity federation.
2. Create pipeline environments `dev` and `prod`, add an approval check on `prod`.
3. Create the pipeline from `pipelines/azure-pipelines.yml`.

## Foundry hosted agents

* Status checked on 11 Dec 2026: Microsoft announced hosted agents as **generally available** in its
  [July-August 2026 Foundry update](https://devblogs.microsoft.com/foundry/whats-new-in-microsoft-foundry-july-august-2026/)
  (they were public preview at Build in June 2026). Some SDK languages (.NET 3.0.0 line) were still preview then.
* Hosted agents are available only in [listed regions](https://learn.microsoft.com/en-us/azure/foundry/agents/concepts/hosted-agents).
* This template provisions the **platform** for them: the Foundry resource and project, and AcrPull on the app's ACR for the
  project's managed identity (Agent Service pulls the agent image from ACR using that identity). If you turn on ACR
  ABAC repository permissions, swap that for *Container Registry Repository Reader*.
* The agents themselves are deployed with azd (`azd ai agent init`, `azd deploy`) or the Foundry SDK, per Microsoft's docs.
  A sensible next step is an `apps/<app>/agents/` folder plus a pipeline step that runs azd against the project this template creates.
* Model deployments are left empty in the example on purpose: pick a model and version that is available in your region and
  fill in `foundryModelDeployments`.

## Things to know before production

* **Networking is public-endpoint based.** Every data service has public network access on, protected by Entra-only auth
  (keys and passwords disabled). PostgreSQL allows Azure-hosted IPs (`0.0.0.0` rule), which includes other tenants' Azure
  resources. For production, add a VNet-integrated Container Apps environment and private endpoints.
* **With APIM on, the backend has public ingress** (APIM outside a VNet can't reach internal ingress). Callers can bypass APIM
  unless you restrict the backend (IP restrictions, or a VNet-injected APIM tier with internal ingress).
* **PostgreSQL**: the app identity is the Entra admin, which is convenient but broad. In production, make an Entra group the
  admin and grant the app identity a narrower role with `pgaadauth_create_principal`.
* **APIM SKU** defaults to Consumption (provisions in minutes). Developer/Premium classic tiers can take 30-45 minutes.
* Key Vault purge protection is turned on automatically for `prod` and cannot be turned off afterwards.
* `appName` must be lowercase letters and numbers; Bicep can't enforce the pattern, Azure will reject bad names at deploy time.

## Validation done

* `bicep build` (Bicep CLI 0.49.2) on `main.bicep` and `bicep build-params` on all example parameter files: no errors or warnings,
  including the `use-recent-api-versions` linter rule.
* `actionlint` on the GitHub workflows; YAML parse of the Azure DevOps pipeline files.
* **Not done:** a real deployment to Azure (no subscription access from here). Run the PR what-if first.
