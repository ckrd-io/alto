mock_provider "aws" {
  mock_data "aws_caller_identity" {
    defaults = {
      account_id = "123456789012"
    }
  }
}

run "state_and_dev_branch_oidc" {
  command = plan

  assert {
    condition     = aws_s3_bucket_versioning.state.versioning_configuration[0].status == "Enabled"
    error_message = "state bucket must be versioned"
  }

  assert {
    condition = anytrue([
      for rule in aws_s3_bucket_server_side_encryption_configuration.state.rule :
      anytrue([
        for algo in rule.apply_server_side_encryption_by_default :
        algo.sse_algorithm == "aws:kms"
      ])
    ])
    error_message = "state bucket must use KMS encryption"
  }

  assert {
    condition     = aws_s3_bucket_public_access_block.state.block_public_acls && aws_s3_bucket_public_access_block.state.restrict_public_buckets
    error_message = "state bucket must block public access"
  }

  assert {
    condition     = aws_dynamodb_table.lock.hash_key == "LockID"
    error_message = "lock table must use the Terraform LockID key"
  }

  assert {
    condition     = strcontains(aws_iam_role.github_dev.assume_role_policy, "repo:ckrd-io/alto:ref:refs/heads/dev")
    error_message = "GitHub OIDC role must trust only refs/heads/dev"
  }

  assert {
    condition     = strcontains(aws_iam_role.github_dev.assume_role_policy, "token.actions.githubusercontent.com")
    error_message = "GitHub OIDC role must trust GitHub Actions"
  }
}
