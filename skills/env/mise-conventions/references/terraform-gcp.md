# Terraform, Terragrunt and GCP with mise

```toml
[tools]
terraform = "1.17.3"
terragrunt = "1.2.4"
tflint = "0.66.0"

[env]
CLOUDSDK_CORE_PROJECT = "my-dev-project"
CLOUDSDK_COMPUTE_REGION = "europe-west1"
CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT = "sa-tf-dev@my-seed-project.iam.gserviceaccount.com"
GOOGLE_IMPERSONATE_SERVICE_ACCOUNT = "sa-tf-dev@my-seed-project.iam.gserviceaccount.com"
TG_LOG_LEVEL = "info"
```

- `terraform` and `terragrunt` here replace `.terraform-version`, tfenv and
  tenv. Keep `required_version` in the Terraform code: it is the range the
  code supports, mise is the pin.
- Terragrunt 1.x reads `TG_*` variables (`TG_LOG_LEVEL`, `TG_DOWNLOAD_DIR`);
  the old `TERRAGRUNT_*` names are deprecated.
- **Impersonation, never a key file**: `CLOUDSDK_AUTH_IMPERSONATE_SERVICE_ACCOUNT`
  for `gcloud`, `GOOGLE_IMPERSONATE_SERVICE_ACCOUNT` for the Google provider.
  A service account email and a project id are identifiers, not secrets: they
  can be committed.
- **`gcloud` is not in the mise registry**: it stays installed with Google's
  installer. Note it as a prerequisite in the README.
- **Per-environment values**: one `mise.<env>.toml` per environment
  (`mise.dev.toml`, `mise.prd.toml`), selected with `MISE_ENV=prd`. Keep prd
  out of the default so nobody plans against prd by accident.
- `TF_VAR_*` secrets go in `mise.local.toml`, never in `mise.toml`.
