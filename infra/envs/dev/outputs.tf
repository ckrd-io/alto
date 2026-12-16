output "peering_ids" {
  value = [
    module.peer_use1_use2.connection_id,
    module.peer_use1_usw1.connection_id,
    module.peer_use1_usw2.connection_id,
    module.peer_use2_usw1.connection_id,
    module.peer_use2_usw2.connection_id,
    module.peer_usw1_usw2.connection_id,
  ]
}

output "indexer_private_ip" {
  value = local.indexer_ip
}

output "validator_private_ips" {
  value = local.validator_ip
}

output "indexer_volume_gib" {
  value = aws_ebs_volume.indexer.size
}

output "cloudfront_domain" {
  value = aws_cloudfront_distribution.dev.domain_name
}

output "certificate_validation" {
  description = "Add these CNAMEs to ckrd.io if ACM stays pending. They are computed after apply."
  value       = aws_acm_certificate.dev.domain_validation_options
}
