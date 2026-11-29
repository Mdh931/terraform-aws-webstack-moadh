# Tests du module avec un fournisseur AWS simulé : rien n'est créé sur AWS,
# aucun identifiant n'est nécessaire.
mock_provider "aws" {
  # Valeurs au format attendu par le provider, à la place des valeurs aléatoires
  mock_resource "aws_lb" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:loadbalancer/app/test/0123456789abcdef"
    }
  }
  mock_resource "aws_lb_target_group" {
    defaults = {
      arn = "arn:aws:elasticloadbalancing:us-east-1:123456789012:targetgroup/test/0123456789abcdef"
    }
  }
  mock_resource "aws_launch_template" {
    defaults = {
      id             = "lt-0123456789abcdef0"
      latest_version = 1
    }
  }
  mock_resource "aws_security_group" {
    defaults = {
      id = "sg-0123456789abcdef0"
    }
  }
}

variables {
  project               = "novasphere"
  environment           = "dev"
  vpc_id                = "vpc-12345678"
  subnet_ids            = ["subnet-aaaa1111", "subnet-bbbb2222"]
  ami_id                = "ami-12345678"
  secret_parameter_name = "/novasphere/dev/app_secret"
}

run "pile_web_conforme" {
  command = apply

  assert {
    condition     = aws_launch_template.web.metadata_options[0].http_tokens == "required"
    error_message = "IMDSv2 doit être obligatoire sur le Launch Template."
  }

  assert {
    condition     = tostring(aws_launch_template.web.block_device_mappings[0].ebs[0].encrypted) == "true"
    error_message = "Le disque des instances doit être chiffré."
  }

  assert {
    condition     = aws_autoscaling_group.web.health_check_type == "ELB"
    error_message = "L'ASG doit utiliser le health check de l'ALB."
  }

  assert {
    condition     = aws_autoscaling_group.web.min_size >= 2
    error_message = "L'ASG doit garder au moins 2 instances."
  }

  assert {
    condition     = aws_lb.web.drop_invalid_header_fields == true
    error_message = "L'ALB doit rejeter les en-têtes HTTP invalides."
  }

  assert {
    condition     = length(aws_security_group.web.ingress) == 1
    error_message = "Le Security Group des instances ne doit avoir qu'une seule règle d'entrée."
  }

  assert {
    condition     = alltrue([for r in aws_security_group.web.ingress : r.from_port == 80 && (r.cidr_blocks == null ? 0 : length(r.cidr_blocks)) == 0])
    error_message = "Les instances ne doivent accepter que le port 80, depuis l'ALB uniquement."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.web.user_data), "/novasphere/dev/app_secret")
    error_message = "Le script de démarrage doit lire le secret de son environnement."
  }

  assert {
    condition     = strcontains(base64decode(aws_launch_template.web.user_data), "Environnement : <strong>dev</strong>")
    error_message = "La page doit afficher son environnement."
  }
}

run "environnement_invalide" {
  command = plan
  variables {
    environment = "staging"
  }
  expect_failures = [var.environment]
}

run "un_seul_subnet" {
  command = plan
  variables {
    subnet_ids = ["subnet-aaaa1111"]
  }
  expect_failures = [var.subnet_ids]
}

run "une_seule_instance" {
  command = plan
  variables {
    min_size = 1
  }
  expect_failures = [var.min_size]
}
