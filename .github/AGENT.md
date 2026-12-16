# CI / GitHub Actions Agent Guide

## Responsibilities
- On `dev` only: cross-compile + artifact generate + TDD/BDD (including the persistence kill test).
- OIDC role `repo:CKRD-IO/alto:ref:refs/heads/dev` may apply after those tests are green. No apply job before that.
- Packer multi-region AMI builds stay manual until Phase 3 is green.

## Status
Fork exists. Branch `dev` points at the upstream pin. No workflow files added in Phase 1. Do not change upstream `.github/workflows/*` except to add a CKRD workflow later.
