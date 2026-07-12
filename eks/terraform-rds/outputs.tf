output "db_endpoint" {
  description = "Host to put in PGHOST (no port)."
  value       = aws_db_instance.postgres.address
}

output "db_port" {
  value = aws_db_instance.postgres.port
}

output "db_name" {
  value = aws_db_instance.postgres.db_name
}

output "db_username" {
  value = aws_db_instance.postgres.username
}

output "db_password" {
  description = "The master password (generated if you did not supply one)."
  value       = local.db_password
  sensitive   = true
}

# Convenience: ready-to-run command to create the Kubernetes secret the app uses.
output "create_secret_command" {
  description = "Run this (after replacing the password) to create the app's DB secret."
  value       = <<-EOT
    kubectl create secret generic db-credentials -n demo-app \
      --from-literal=PGHOST=${aws_db_instance.postgres.address} \
      --from-literal=PGPORT=5432 \
      --from-literal=PGUSER=${aws_db_instance.postgres.username} \
      --from-literal=PGPASSWORD='<run: terraform output -raw db_password>' \
      --from-literal=PGDATABASE=${aws_db_instance.postgres.db_name} \
      --from-literal=PGSSL=true
  EOT
}
