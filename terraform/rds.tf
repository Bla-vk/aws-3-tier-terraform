resource "aws_db_subnet_group" "mydbsubnets" {
  name = "mytf-db-subnets"
  subnet_ids = [
    aws_subnet.Subnet3.id,
    aws_subnet.Subnet4.id
  ]

  tags = {
    Name = "MyTF-DB-Subnets"
  }
}

resource "aws_db_instance" "mydb" {
  identifier        = "mytf-db"
  engine            = "mysql"
  engine_version    = "8.0"
  instance_class    = "db.t3.micro"
  allocated_storage = 20
  storage_encrypted = true

  db_name  = "appdb"
  username = "admin"

  manage_master_user_password = true

  db_subnet_group_name   = aws_db_subnet_group.mydbsubnets.name
  vpc_security_group_ids = [aws_security_group.db_sg.id]
  publicly_accessible    = false
  multi_az               = false

  backup_retention_period = 1
  skip_final_snapshot     = true
  deletion_protection     = false

  tags = {
    Name = "MyTF-DB"
  }
}