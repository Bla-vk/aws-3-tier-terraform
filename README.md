# AWS 3-Tier Architecture with Terraform (eu-west-2)

[![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC)](https://www.terraform.io/)
[![AWS](https://img.shields.io/badge/Cloud-AWS-FF9900)](https://aws.amazon.com/)

A three-tier web stack on AWS, defined entirely in Terraform: an Application Load Balancer in public subnets, an Auto Scaling Group of Apache servers in private subnets, and an encrypted RDS MySQL database in the same private subnets, across two Availability Zones.

This is my own deployment of an open-source project, [Sighakolli-MohanSai/aws-3-tier-terraform](https://github.com/Sighakolli-MohanSai/aws-3-tier-terraform). I read every file, moved it to a different region, fixed what stopped it from running there, reorganised it, added the database tier the original describes but does not contain, deployed it, tested it, and destroyed it. The changes are listed below.

## Architecture

```text
                    Internet
                        |
                Internet Gateway
                        |
        +---------------+---------------+
        |   Public subnets (2 AZs)      |
        |   Application Load Balancer   |
        |   NAT Gateway (AZ a)          |
        +---------------+---------------+
                        | port 80
        +---------------+---------------+
        |   Private subnets (2 AZs)     |
        |   Auto Scaling Group          |
        |   2 to 4 x t3.micro (Apache)  |
        |                               |
        |   RDS MySQL (db.t3.micro)     |
        +-------------------------------+
              app to database: port 3306
```

| Layer | Resources |
|---|---|
| Network | VPC `10.0.0.0/22`, 2 public and 2 private subnets in `eu-west-2a` and `eu-west-2b`, internet gateway, NAT gateway with Elastic IP, public and private route tables |
| Web | Application Load Balancer, HTTP listener on port 80, target group with a health check on `/` |
| Application | Launch template (Amazon Linux 2023, `t3.micro`, Apache installed by user data), Auto Scaling Group (min 2, desired 2, max 4), CPU target-tracking policy at 50% |
| Database | RDS MySQL 8.0 on `db.t3.micro`, 20 GB, encrypted at rest, in a DB subnet group over the two private subnets, not publicly accessible. The master password is generated and stored by RDS in Secrets Manager, so it is never in the code or the state file |
| Security | Three security groups: ALB (80 and 443 from the internet), app (80 from the ALB only), database (3306 from the app only) |
| Monitoring | CloudWatch alarm on ALB 5xx errors |

26 resources in total (confirmed by `terraform plan`).

## What I changed from the original

| Change | Why |
|---|---|
| Region `us-east-2` to `eu-west-2` in `provider.tf` and the AZs in `subnet.tf` | The rest of my AWS work is in London |
| Hardcoded AMI replaced with an SSM parameter lookup for the latest Amazon Linux 2023 | AMI IDs are specific to a region and go out of date |
| Added `outputs.tf` with `alb_dns_name` | The original gave no way to find the load balancer address without the console |
| Ran `terraform fmt` | Tidied formatting in `cloudwatch.tf` |
| Moved all Terraform files into `terraform/` and gave them consistent snake_case names | A cleaner repository, with documentation and screenshots at the root |
| Added `rds.tf`: DB subnet group and RDS MySQL instance with a managed master password | The original README describes an RDS tier but the repository has no `rds.tf` |
| Added `db_endpoint` and `db_secret_arn` outputs | To test the database tier and find its secret |
| The launch template's user data now checks that the database accepts connections on port 3306 and reports the result on the web page | Proves the app tier can reach the database without a login or any password in the code |
| Added `tfplan` to `.gitignore` | A saved plan file should not be committed |

## Run it

Needs Terraform, the AWS CLI, and credentials that can create these resources.

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=eu-west-2

cd terraform
terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

The database takes 5 to 10 minutes to create, and the instances start after it, so allow 10 to 15 minutes in total. Then:

```bash
curl http://$(terraform output -raw alb_dns_name)
```

Expected response:

```html
<h1>Terraform 3-Tier Application</h1>
<p>Database reachable on port 3306</p>
```

A 502 or 503 in the first minutes means the instances are still starting. Use the load balancer address (`alb_dns_name`) for this, not the database address.

Check target health:

```bash
TG=$(aws elbv2 describe-target-groups --names MyTF-TG --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn $TG --query 'TargetHealthDescriptions[].TargetHealth.State'
```

Both targets should report `healthy`.

Check the database, and check that it is private:

```bash
aws rds describe-db-instances --db-instance-identifier mytf-db \
  --query 'DBInstances[0].[DBInstanceStatus,PubliclyAccessible,MultiAZ,Endpoint.Address]'

# from outside the VPC this should print: blocked
timeout 5 bash -c "</dev/tcp/$(terraform output -raw db_endpoint)/3306" && echo open || echo blocked
```

## Clean up

```bash
terraform destroy
terraform state list    # should print nothing
```

`skip_final_snapshot = true` lets the destroy finish without keeping a database snapshot. That is right for a lab and wrong for real data.

**Cost:** the NAT gateway, the load balancer and the database bill for every hour they exist, so destroy the stack after testing. Together with two `t3.micro` instances this is roughly $0.12 to $0.14 an hour in eu-west-2, plus the 20 GB of database storage.

## Results

I deployed it in `eu-west-2`, tested it, then destroyed it with `terraform destroy`. I did this in two stages: the original stack first (24 resources), then again with the database tier added (26).

### Stage 1: the web and application tiers

**The plan** showed 24 resources to add.

![terraform plan: 24 to add](screenshots/01-terraform-plan.png)

**The page** was served through the load balancer's public address.

![Page served through the ALB](screenshots/02-browser-page.png)

**Both targets** in the target group reported `healthy`.

![Target health: healthy, healthy](screenshots/03-target-health-healthy.png)

**The VPC resource map** shows two public and two private subnets across `eu-west-2a` and `eu-west-2b`, the internet gateway on the public route table and the NAT gateway on the private one.

![VPC resource map](screenshots/04-vpc-resource-map.png)

### Stage 2: the database tier

**The plan** grew to 26 resources, with the new `db_endpoint` and `db_secret_arn` outputs.

![terraform plan: 26 to add](screenshots/06-terraform-plan-with-rds.png)

**The database** was created and reached `Available` as a `db.t3.micro` MySQL instance.

![RDS instance available](screenshots/05-rds-available.png)

**Its configuration** shows storage encryption enabled, 20 GiB, no Multi-AZ and the `appdb` database. The ARN is hidden.

![RDS configuration](screenshots/07-rds-configuration.png)

**The master password** is held in Secrets Manager, created by RDS. I never saw it and it is not in the code or the state file. The description is hidden because it contains the account ID.

![Secrets Manager entry](screenshots/10-secrets-manager.png)

**The app tier can reach the database.** The instances check port 3306 on start-up and add the result to the page.

![Page reporting the database is reachable](screenshots/08-page-database-reachable.png)

**The internet cannot.** The same check run from my laptop, outside the VPC, is blocked.

![Connection from outside the VPC is blocked](screenshots/09-laptop-connection-blocked.png)

## Limits

I have documented these rather than hidden them:

- **The database check tests the network path only.** It proves the security groups and routing let the app tier reach port 3306. It does not log in, and there is no application using the database yet.
- **The database is single-AZ** (`multi_az = false`) to keep the cost down, so an AZ failure would take it offline. It also has no final snapshot on destroy, only one day of automated backups while it exists.
- **HTTP only.** The ALB security group opens port 443, but there is no HTTPS listener or certificate.
- **One NAT gateway,** in a single AZ. If that AZ fails, the private instances lose outbound internet. A production setup would use one per AZ.
- **The ASG uses EC2 health checks,** not load balancer health checks, so an instance whose web server has stopped is not replaced automatically.
- **Local state.** There is no remote backend, so state lives on the machine that ran `apply`.
- **Fixed resource names,** such as `MyTF-Lb`, so two copies cannot run in one account and region at the same time.

## What I would do next

- Split the code into modules (network, security, app, database) and keep the root module as the wiring.
- Make the database Multi-AZ and add a second NAT gateway.
- Run a small application that actually reads and writes to the database, fetching the password from Secrets Manager through an instance role.
- Move state to S3 with locking.
- Add an HTTPS listener with a certificate, and switch the ASG to load balancer health checks.
- Run `terraform fmt -check` and `terraform validate` in GitHub Actions.

## Credit

Original project by [Sighakolli-MohanSai](https://github.com/Sighakolli-MohanSai/aws-3-tier-terraform). Changes and deployment by Precious Awoyemi.
