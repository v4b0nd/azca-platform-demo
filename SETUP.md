# Demo setup: deploy sample-web to dev from GitHub Actions

The pipeline in `.github/workflows/deploy.yml` deploys **only `apps/sample-web` to `dev`**, into the resource group
`rg-sample-web-dev` (convention: one resource group per app per environment, `rg-<app>-<env>`).
Pull requests to `main` run a Bicep **what-if** only. A push to `main`, or a manual run, deploys.

It logs in to Azure with **OIDC (workload identity federation)**, so no client secret is stored in GitHub.
You need to do the four steps below once. They need an Azure subscription where you can create an app registration
and assign roles (Owner, or User Access Administrator + Contributor), and admin rights on this GitHub repo.

Run them in a shell with the Azure CLI (`az login` done) and, for step 4, the GitHub CLI (`gh auth login` done).
Azure Cloud Shell (Bash) has both.

```bash
REPO="v4b0nd/azca-platform-demo"
SUBSCRIPTION_ID="$(az account show --query id -o tsv)"   # or set it explicitly
TENANT_ID="$(az account show --query tenantId -o tsv)"
LOCATION="uksouth"                                        # any region that has Azure Container Apps
```

## 1. Create the app registration (the pipeline's identity)

```bash
APP_ID=$(az ad app create --display-name "gh-azca-platform-demo-dev" --query appId -o tsv)
az ad sp create --id "$APP_ID" -o none
echo "AZURE_CLIENT_ID = $APP_ID"
```

## 2. Give it roles on the subscription

The deploy script creates the resource group, so the roles go on the subscription.
The templates also create role assignments (for example AcrPull for the app's managed identity),
which is why it needs an RBAC role as well as Contributor.

```bash
SCOPE="/subscriptions/$SUBSCRIPTION_ID"
az role assignment create --assignee "$APP_ID" --role "Contributor" --scope "$SCOPE" -o none
az role assignment create --assignee "$APP_ID" --role "Role Based Access Control Administrator" --scope "$SCOPE" -o none
```

For anything beyond a demo, narrow this: pre-create `rg-sample-web-dev`, assign the roles on that resource group only
(and change `scripts/deploy.sh` to skip `az group create`), and add a condition to the RBAC role that limits which roles
it can assign.

## 3. Add the federated credential (trust GitHub's `dev` environment)

The workflow jobs run in the GitHub environment `dev` (the PR what-if job too), so one credential covers both.

```bash
az ad app federated-credential create --id "$APP_ID" --parameters "{
  \"name\": \"github-env-dev\",
  \"issuer\": \"https://token.actions.githubusercontent.com\",
  \"subject\": \"repo:${REPO}:environment:dev\",
  \"audiences\": [\"api://AzureADTokenExchange\"]
}"
```

If the Azure login step later fails with an `AADSTS700213` / "no matching federated identity record" error,
the error message shows the subject GitHub actually sent. Make the credential's subject match it exactly.

## 4. Create the GitHub environment and its variables

These are **variables, not secrets**: none of them is sensitive, and the workflow reads them as `vars.*`.

```bash
gh api -X PUT "repos/$REPO/environments/dev" > /dev/null
gh variable set AZURE_CLIENT_ID       --env dev --repo "$REPO" --body "$APP_ID"
gh variable set AZURE_TENANT_ID       --env dev --repo "$REPO" --body "$TENANT_ID"
gh variable set AZURE_SUBSCRIPTION_ID --env dev --repo "$REPO" --body "$SUBSCRIPTION_ID"
gh variable set AZURE_LOCATION        --env dev --repo "$REPO" --body "$LOCATION"
```

Or in the browser: repo **Settings > Environments > New environment** `dev`, then add the four entries under
**Environment variables**.

## 5. Run it

* Re-run the **deploy** workflow on the open pull request: the `what-if` job shows what would be created in `rg-sample-web-dev`.
* Merge to `main` (or **Actions > deploy > Run workflow** on `main`): the `dev` job provisions the platform, builds
  `apps/sample-web/frontend` in ACR with `az acr build`, and rolls the container app to that image.
  The log ends with `Frontend: https://...`. Open it and you should see "Deployed by the ACA platform pipeline".

The first deploy takes several minutes (Log Analytics, ACR, Key Vault, Container Apps environment).

## Clean up

```bash
KV=$(az keyvault list -g rg-sample-web-dev --query "[0].name" -o tsv)
az group delete -n rg-sample-web-dev --yes
az keyvault purge --name "$KV"
```

Purge the Key Vault after deleting the group. Deleting only soft-deletes it, and its name is derived from the resource
group, so a later deploy into a recreated `rg-sample-web-dev` would fail on the name clash. (Purge protection is off in
dev, so the purge is allowed. Do not do this for prod.)

## Things that can trip up a fresh subscription

* **Resource providers.** A new subscription may not have `Microsoft.App`, `Microsoft.ContainerRegistry`,
  `Microsoft.OperationalInsights`, `Microsoft.Insights`, `Microsoft.KeyVault` and `Microsoft.ManagedIdentity` registered.
  Deployments normally register them, but if one fails with `MissingSubscriptionRegistration`, run
  `az provider register --namespace <name>` for it.
* **ACR Tasks (`az acr build`).** Some subscription types, such as free trials, have had ACR Tasks restricted.
  If the build step fails with a message about tasks not being allowed, build and push the image another way
  (for example `docker build` + `docker push` in the workflow) or use a pay-as-you-go subscription.
