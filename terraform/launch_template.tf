data "aws_ssm_parameter" "al2023" {
  name = "/aws/service/ami-amazon-linux-latest/al2023-ami-kernel-default-x86_64"
}

resource "aws_launch_template" "mylt" {
  name = "MyTF-App-LT"

  image_id      = data.aws_ssm_parameter.al2023.value
  instance_type = "t3.micro"

  vpc_security_group_ids = [
    aws_security_group.app-sg.id
  ]

  user_data = base64encode(<<-EOF
              #!/bin/bash
              yum update -y
              yum install -y httpd
              systemctl start httpd
              systemctl enable httpd
              echo "<h1>Terraform 3-Tier Application</h1>" > /var/www/html/index.html
              if timeout 5 bash -c "</dev/tcp/${aws_db_instance.mydb.address}/3306"; then
                echo "<p>Database reachable on port 3306</p>" >> /var/www/html/index.html
              else
                echo "<p>Database NOT reachable</p>" >> /var/www/html/index.html
              fi
              EOF
  )

  tag_specifications {
    resource_type = "instance"

    tags = {
      Name = "Terraform-App-Server"
    }
  }
}