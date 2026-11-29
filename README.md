# AWS 3-Tier Architecture with Terraform (eu-west-2)

[![Terraform](https://img.shields.io/badge/IaC-Terraform-7B42BC)](https://www.terraform.io/)
[![AWS](https://img.shields.io/badge/Cloud-AWS-FF9900)](https://aws.amazon.com/)

A highly available web stack on AWS, defined entirely in Terraform: an Application Load Balancer in public subnets in front of an Auto Scaling Group of Apache servers in private subnets, spread across two Availability Zones.

This is my own deployment of an open-source project, [Sighakolli-MohanSai/aws-3-tier-terraform](https://github.com/Sighakolli-MohanSai/aws-3-tier-terraform). I read every file, moved it to a different region, fixed what stopped it from running there, deployed it, tested it, and destroyed it. The changes are listed below.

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
        +---------------+---------------+
                        | port 3306
                 Database security group
                 (no database deployed, see Limits)
```

| Layer | Resources |
|---|---|
| Network | VPC `10.0.0.0/22`, 2 public and 2 private subnets in `eu-west-2a` and `eu-west-2b`, internet gateway, NAT gateway with Elastic IP, public and private route tables |
| Web | Application Load Balancer, HTTP listener on port 80, target group with a health check on `/` |
| Application | Launch template (Amazon Linux 2023, `t3.micro`, Apache installed by user data), Auto Scaling Group (min 2, desired 2, max 4), CPU target-tracking policy at 50% |
| Security | Three security groups: ALB (80 and 443 from the internet), app (80 from the ALB only), database (3306 from the app only) |
| Monitoring | CloudWatch alarm on ALB 5xx errors |

24 resources in total (confirmed by `terraform plan`).

## What I changed from the original

| Change | Why |
|---|---|
| Region `us-east-2` to `eu-west-2` in `provider.tf` and the AZs in `subnet.tf` | The rest of my AWS work is in London |
| Hardcoded AMI replaced with an SSM parameter lookup for the latest Amazon Linux 2023 | AMI IDs are specific to a region and go out of date |
| Added `outputs.tf` with `alb_dns_name` | The original gave no way to find the load balancer address without the console |
| Ran `terraform fmt` | Tidied formatting in `cloudwatch.tf` |
| Added `tfplan` to `.gitignore` | A saved plan file should not be committed |

## Run it

Needs Terraform, the AWS CLI, and credentials that can create these resources.

```bash
export AWS_PROFILE=<your-profile>
export AWS_REGION=eu-west-2

terraform init
terraform fmt
terraform validate
terraform plan -out=tfplan
terraform apply tfplan
```

Wait 3 to 5 minutes for the instances to start, then:

```bash
curl http://$(terraform output -raw alb_dns_name)
```

Expected response: `<h1>Terraform 3-Tier Application</h1>`. A 502 or 503 in the first minutes means the instances are still installing Apache.

Check target health:

```bash
TG=$(aws elbv2 describe-target-groups --names MyTF-TG --query 'TargetGroups[0].TargetGroupArn' --output text)
aws elbv2 describe-target-health --target-group-arn $TG --query 'TargetHealthDescriptions[].TargetHealth.State'
```

Both targets should report `healthy`.

## Clean up

```bash
terraform destroy
terraform state list    # should print nothing
```

**Cost:** the NAT gateway and the load balancer bill for every hour they exist, so destroy the stack after testing. Together with two `t3.micro` instances this is roughly $0.10 to $0.12 an hour in eu-west-2.

## Results

I deployed it in `eu-west-2`, tested it, then destroyed it with `terraform destroy`.

**The plan** shows 24 resources to add and the new `alb_dns_name` output.

![terraform plan: 24 to add](screenshots/01-terraform-plan.png)

**The page** is served through the load balancer's public address.

![Page served through the ALB](screenshots/02-browser-page.png)

**Both targets** in the target group reported `healthy`.

![Target health: healthy, healthy](screenshots/03-target-health-healthy.png)

**The VPC resource map** shows two public and two private subnets across `eu-west-2a` and `eu-west-2b`, the internet gateway on the public route table and the NAT gateway on the private one.

![VPC resource map](screenshots/04-vpc-resource-map.png)

## Limits

I have documented these rather than hidden them:

- **No database.** The original README describes an RDS tier, but the repository has no `rds.tf`. Only the database security group exists, so this deploys two tiers plus the network rules for a third.
- **HTTP only.** The ALB security group opens port 443, but there is no HTTPS listener or certificate.
- **One NAT gateway,** in a single AZ. If that AZ fails, the private instances lose outbound internet. A production setup would use one per AZ.
- **The ASG uses EC2 health checks,** not load balancer health checks, so an instance whose web server has stopped is not replaced automatically.
- **Local state.** There is no remote backend, so state lives on the machine that ran `apply`.
- **Fixed resource names,** such as `MyTF-Lb`, so two copies cannot run in one account and region at the same time.

## What I would do next

- Add an RDS MySQL instance and a DB subnet group in the private subnets, with the password kept out of the code.
- Move state to S3 with locking.
- Add a second NAT gateway and an HTTPS listener.
- Switch the ASG to load balancer health checks.
- Run `terraform fmt -check` and `terraform validate` in GitHub Actions.

## Credit

Original project by [Sighakolli-MohanSai](https://github.com/Sighakolli-MohanSai/aws-3-tier-terraform). Changes and deployment by Precious Awoyemi.
