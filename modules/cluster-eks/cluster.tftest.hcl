mock_provider "aws" {
  mock_data "aws_availability_zones" {
    defaults = {
      names = ["ap-south-1a", "ap-south-1b", "ap-south-1c"]
    }
  }

  mock_resource "aws_iam_role" {
    defaults = {
      arn = "arn:aws:iam::000000000000:role/mock"
    }
  }

  mock_resource "aws_kms_key" {
    defaults = {
      arn = "arn:aws:kms:ap-south-1:000000000000:key/00000000-0000-0000-0000-000000000000"
    }
  }

  mock_resource "aws_eks_cluster" {
    defaults = {
      endpoint              = "https://aegis-test.example.invalid"
      certificate_authority = [{ data = "Y2E=" }]
      identity              = [{ oidc = [{ issuer = "https://oidc.example.invalid/id/mock" }] }]
    }
  }
}

variables {
  name              = "aegis-test"
  region            = "ap-south-1"
  api_allowed_cidrs = ["203.0.113.4/32"]
}

run "is_locked_down_and_keeps_the_contract" {
  assert {
    condition     = aws_eks_cluster.this.vpc_config[0].public_access_cidrs == toset(["203.0.113.4/32"])
    error_message = "The API must be reachable only from the listed ranges."
  }

  assert {
    condition     = aws_eks_cluster.this.encryption_config[0].resources == toset(["secrets"]) && aws_kms_key.secrets.enable_key_rotation
    error_message = "Kubernetes Secrets must be encrypted with a key that rotates."
  }

  assert {
    condition     = alltrue([for s in aws_subnet.public : !s.map_public_ip_on_launch]) && length(aws_subnet.private) == 2
    error_message = "Nodes go in two private subnets, and public subnets must not hand out public IPs."
  }

  assert {
    condition     = output.name == "aegis-test" && yamldecode(output.kubeconfig).users[0].user.exec.command == "aws"
    error_message = "Every cluster module must output name and kubeconfig, and on EKS the kubeconfig signs in with the aws CLI."
  }
}

run "refuses_an_api_open_to_the_internet" {
  command = plan

  variables {
    api_allowed_cidrs = ["0.0.0.0/0"]
  }

  expect_failures = [var.api_allowed_cidrs]
}
