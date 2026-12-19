# Bootstrap

`versions.tf` declares an S3 backend aimed at the state bucket this stack creates. The bucket does not exist yet on the first run, so create the stack with local state and migrate after.

1. Add a temporary `backend_override.tf` next to `versions.tf`:

```hcl
terraform {
  backend "local" {}
}
```

2. Initialize and apply with that local backend:

```sh
tofu init
tofu apply
```

3. Remove `backend_override.tf`, then migrate the local state into S3:

```sh
tofu init -migrate-state -backend-config=backend.hcl.example
```

`backend.hcl.example` sets the bucket, key, region, lock table, and encryption flag.
