output "alb_dns_name" {
  value = aws_lb.myalb.dns_name
}

output "db_endpoint" {
  value = aws_db_instance.mydb.address
}

output "db_secret_arn" {
  value = aws_db_instance.mydb.master_user_secret[0].secret_arn
}