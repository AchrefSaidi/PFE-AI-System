terraform {
  required_version = ">= 1.10.5"
  
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = ">= 5.70"
    }
  }
}

data "aws_caller_identity" "current" {}
data "aws_region" "current" {}

locals {
  agent_name = "${var.agent_name}-${var.environment}"
  
  common_tags = merge(var.tags, {
    Name        = local.agent_name
    Environment = var.environment
  })
}

# Bedrock Agent
resource "aws_bedrockagent_agent" "this" {
  agent_name                  = local.agent_name
  agent_resource_role_arn     = aws_iam_role.agent.arn
  idle_session_ttl_in_seconds = var.idle_session_ttl_in_seconds
  foundation_model            = var.foundation_model
  description = var.description != "" ? var.description : "${local.agent_name} Bedrock Agent"
  instruction                 = var.instruction
  prepare_agent               = var.prepare_agent
  agent_collaboration         = var.agent_collaboration

  tags = local.common_tags

  depends_on = [
    aws_iam_role_policy_attachment.agent
  ]
}

resource "aws_iam_role" "agent" {
  name = "${local.agent_name}-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "bedrock.amazonaws.com"
        }
        Condition = {
          StringEquals = {
            "aws:SourceAccount" = data.aws_caller_identity.current.account_id
          }
          ArnLike = {
            "aws:SourceArn" = "arn:aws:bedrock:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:agent/*"
          }
        }
      }
    ]
  })

  tags = local.common_tags
}

resource "aws_iam_policy" "agent" {
  name        = "${local.agent_name}-policy"
  description = "Policy for ${local.agent_name} to access required resources"

  policy = jsonencode({
    Version = "2012-10-17"
    Statement = concat(
      [
        {
          Effect = "Allow"
          Action = [
            "bedrock:InvokeModel",
            "bedrock:InvokeModelWithResponseStream",
            "bedrock:GetInferenceProfile",
            "bedrock:UseInferenceProfile"
          ]
          Resource = var.model_resources
        },
        {
          Effect = "Allow"
          Action = [
            "bedrock:GetInferenceProfile",
            "bedrock:UseInferenceProfile"
          ]
          Resource = "arn:aws:bedrock:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:inference-profile/*"
        }
      ],
      var.knowledge_base_arn != null ? [
        {
          Effect = "Allow"
          Action = [
            "bedrock:Retrieve",
            "bedrock:RetrieveAndGenerate",
            "bedrock-agent:Retrieve",
            "bedrock-agent-runtime:Retrieve",
            "bedrock-agent:RetrieveAndGenerate",
            "bedrock-agent-runtime:RetrieveAndGenerate"
          ]
          Resource = [var.knowledge_base_arn]
        }
      ] : [],
      length(var.s3_bucket_arns) > 0 ? [
        {
          Effect = "Allow"
          Action = [
            "s3:GetObject",
            "s3:ListBucket",
            "s3:PutObject"
          ]
          Resource = flatten([
            var.s3_bucket_arns,
            [for arn in var.s3_bucket_arns : "${arn}/*"]
          ])
        }
      ] : [],
      var.agent_collaboration == "SUPERVISOR" ? [
        {
          Effect = "Allow"
          Action = [
            "bedrock:GetAgent",
            "bedrock:GetAgentAlias",
            "bedrock:InvokeAgent",
            "bedrock-agent-runtime:InvokeAgent"
          ]
          Resource = [
            "arn:aws:bedrock:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:agent/*",
            "arn:aws:bedrock:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:agent-alias/*"
          ]
        }
      ] : [],
      var.allow_supervisor_invoke ? [
        {
          Effect = "Allow"
          Action = [
            "bedrock-agent-runtime:InvokeAgent"
          ]
          Resource = length(var.supervisor_agent_arns) > 0 ? var.supervisor_agent_arns : [
            "arn:aws:bedrock:${data.aws_region.current.name}:${data.aws_caller_identity.current.account_id}:agent/*"
          ]
        }
      ] : []
    )
  })
}

resource "aws_iam_role_policy_attachment" "agent" {
  role       = aws_iam_role.agent.name
  policy_arn = aws_iam_policy.agent.arn
}

resource "aws_bedrockagent_agent_knowledge_base_association" "this" {
  count = var.knowledge_base_id != null ? 1 : 0

  agent_id             = aws_bedrockagent_agent.this.id
  description          = "Knowledge base association for ${local.agent_name}"
  knowledge_base_id    = var.knowledge_base_id
  knowledge_base_state = "ENABLED"

  depends_on = [aws_bedrockagent_agent.this]
}

resource "aws_bedrockagent_agent_alias" "this" {
  count = var.create_alias ? 1 : 0
  
  agent_id         = aws_bedrockagent_agent.this.id
  agent_alias_name = var.alias_name
  
  lifecycle {
    replace_triggered_by = [
      aws_bedrockagent_agent.this.foundation_model,
      aws_bedrockagent_agent.this.instruction
    ]
  }
  tags = local.common_tags
}
