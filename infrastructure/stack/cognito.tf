resource "aws_cognito_user_pool" "dbi_agents" {
  name = "dbi-agents-${terraform.workspace}"

  password_policy {
    minimum_length    = 8
    require_lowercase = false
    require_numbers   = false
    require_symbols   = false
    require_uppercase = false
  }

  admin_create_user_config {
    allow_admin_create_user_only = true
  }

  tags = {
    Name        = "dbi-agents-${terraform.workspace}"
    Environment = terraform.workspace
  }
}

resource "aws_cognito_user_pool_client" "dbi_agents" {
  name         = "dbi-agents-client-${terraform.workspace}"
  user_pool_id = aws_cognito_user_pool.dbi_agents.id

  generate_secret                      = false
  prevent_user_existence_errors        = "ENABLED"
  explicit_auth_flows                  = ["ADMIN_NO_SRP_AUTH", "USER_PASSWORD_AUTH"]
  supported_identity_providers         = ["COGNITO"]

  access_token_validity  = 24
  id_token_validity      = 24
  refresh_token_validity = 30

  token_validity_units {
    access_token  = "hours"
    id_token      = "hours"
    refresh_token = "days"
  }
}

resource "aws_cognito_user" "rootcapital_user" {
  user_pool_id = aws_cognito_user_pool.dbi_agents.id
  username     = "rootcapital"

  attributes = {
    email          = "admin@rootcapital.com"
    email_verified = true
  }

  password = "rootcapital!"
  message_action = "SUPPRESS"
}
