# Terraform / Terragrunt hooks

`pre-commit-terraform` hooks are scripts that call the binaries on `PATH`:
`terraform`, `terragrunt` and `tflint` come from `mise.toml`
(`mise-conventions`), so the hook and a manual run share one version.

```yaml
  - repo: https://github.com/antonbabenko/pre-commit-terraform
    rev: 52c56ec8f239981bed34adb0ef9bfc07d80639df  # frozen: v1.110.0
    hooks:
      - id: terraform_fmt
      - id: terragrunt_fmt
      - id: terraform_tflint
        args:
          - --args=--config=__GIT_WORKING_DIR__/.tflint.hcl
```

`.tflint.hcl` at the root:

```hcl
plugin "terraform" {
  enabled = true
  preset  = "recommended"
}

plugin "google" {
  enabled = true
  version = "<latest>"
  source  = "github.com/terraform-linters/tflint-ruleset-google"
}
```

- `terragrunt_fmt` formats `terragrunt.hcl`, `root.hcl` and the other `.hcl`
  files; `terraform_fmt` the `.tf` files.
- `terraform_tflint` runs `tflint --init` (plugin download) on first use; CI
  caches nothing for it and that is fine.
- **Not in the hook**: `terraform_validate` and `terragrunt_validate` need
  `init` (provider downloads, a network call), and `plan` needs credentials.
  They run in CI (`terragrunt-modular-style`).
- `terraform_trivy` (misconfigurations) can be added when `trivy` is pinned in
  `mise.toml`.
