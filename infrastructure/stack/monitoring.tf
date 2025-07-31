resource "aws_cloudwatch_dashboard" "dbi_agents" {
  dashboard_name = "DBI-Agents-${terraform.workspace}"

  dashboard_body = jsonencode({
    widgets = [
      # Row 1: Core Application Health
      {
        type   = "metric"
        x      = 0
        y      = 0
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ECS", "CPUUtilization", "ServiceName", aws_ecs_service.dbi_agents.name, "ClusterName", aws_ecs_cluster.dbi_agents.name],
            [".", "MemoryUtilization", ".", ".", ".", "."],
            ["AWS/ApplicationELB", "RequestCount", "LoadBalancer", aws_lb.dbi_agents.arn_suffix],
            [".", "ResponseTime", ".", "."]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "ECS Service Performance (CPU: 512, Memory: 1024MB)"
          period = 300
        }
      },
      
      # Row 1: Database Performance
      {
        type   = "metric"
        x      = 12
        y      = 0
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/RDS", "CPUUtilization", "DBClusterIdentifier", aws_rds_cluster.dbi_agents_db.cluster_identifier],
            [".", "DatabaseConnections", ".", "."],
            [".", "ServerlessDatabaseCapacity", ".", "."]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "Database Performance"
          period = 300
        }
      },
      
      # Row 2: Bedrock Agents Activity
      {
        type   = "metric"
        x      = 0
        y      = 6
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/Bedrock", "Invocations", "AgentId", module.dbi_agents_supervisor.agent_id, { "label": "Supervisor Agent" }],
            [".", "InvocationClientErrors", ".", ".", { "label": "Supervisor Errors" }],
            [".", "Invocations", ".", module.dbi_agents_acra_agent.agent_id, { "label": "ACRA Agent" }],
            [".", "InvocationClientErrors", ".", ".", { "label": "ACRA Errors" }],
            [".", "Invocations", ".", module.dbi_agents_dbi_agent.agent_id, { "label": "DBI Agent" }],
            [".", "InvocationClientErrors", ".", ".", { "label": "DBI Errors" }]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "Bedrock Agents Activity"
          period = 300
        }
      },
      
      # Row 2: Bedrock Model Token Usage  
      {
        type   = "metric"
        x      = 12
        y      = 6
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/Bedrock", "InputTokenCount", "ModelId", "eu.anthropic.claude-3-haiku-20240307-v1:0", { "label": "Supervisor Haiku Input" }],
            [".", "OutputTokenCount", ".", ".", { "label": "Supervisor Haiku Output" }],
            [".", "InputTokenCount", ".", "eu.anthropic.claude-sonnet-4-20250514-v1:0", { "label": "ACRA/DBI Sonnet Input" }],
            [".", "OutputTokenCount", ".", ".", { "label": "ACRA/DBI Sonnet Output" }]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "Bedrock Model Token Usage"
          period = 3600
          stat   = "Sum"
        }
      },

      # Row 3: ECS Service Health
      {
        type   = "metric"
        x      = 0
        y      = 12
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/ECS", "RunningTaskCount", "ServiceName", aws_ecs_service.dbi_agents.name, "ClusterName", aws_ecs_cluster.dbi_agents.name],
            [".", "PendingTaskCount", ".", ".", ".", "."],
            [".", "TaskSetCount", ".", ".", ".", "."]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "ECS Task Health"
          period = 300
        }
      },

      # Row 3: S3 Knowledge Base Activity
      {
        type   = "metric"
        x      = 12
        y      = 12
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/S3", "BucketRequests", "BucketName", aws_s3_bucket.dbi_agents_knowledgebase.bucket, "FilterId", "EntireBucket"],
            [".", "NumberOfObjects", ".", ".", "StorageType", "AllStorageTypes"]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "Knowledge Base S3 Activity"
          period = 300
        }
      },

      # Row 4: X-Ray Service Map and Traces
      {
        type   = "metric"
        x      = 0
        y      = 18
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/X-Ray", "ResponseTime", "ServiceName", "dbi-agents-app"],
            [".", "ErrorRate", ".", "."],
            [".", "ThrottleRate", ".", "."]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "X-Ray Distributed Tracing"
          period = 300
        }
      },

      # Row 4: Bedrock Model Success/Failures
      {
        type   = "metric"
        x      = 12
        y      = 18
        width  = 12
        height = 6
        properties = {
          metrics = [
            ["AWS/Bedrock", "Invocations", "ModelId", "eu.anthropic.claude-3-haiku-20240307-v1:0"],
            [".", "InvocationClientErrors", ".", "."],
            [".", "InvocationServerErrors", ".", "."],
            [".", "Invocations", ".", "eu.anthropic.claude-sonnet-4-20250514-v1:0"],
            [".", "InvocationClientErrors", ".", "."],
            [".", "InvocationServerErrors", ".", "."]
          ]
          view   = "timeSeries"
          region = var.aws_region
          title  = "Bedrock Model Success/Failures"
          period = 300
        }
      },

      # Row 5: Application Error Logs
      {
        type   = "log"
        x      = 0
        y      = 24
        width  = 24
        height = 6
        properties = {
          query   = "SOURCE '/ecs/dbi-agents-${terraform.workspace}' | fields @timestamp, @message | filter @message like /ERROR/ | sort @timestamp desc | limit 50"
          region  = var.aws_region
          title   = "Application Error Patterns"
          view    = "table"
        }
      }
    ]
  })
}


# Alert: High Error Rate
resource "aws_cloudwatch_metric_alarm" "high_errors" {
  alarm_name          = "dbi-agents-high-errors-${terraform.workspace}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "2"
  metric_name         = "HTTPCode_Target_5XX_Count"
  namespace           = "AWS/ApplicationELB"
  period              = "300"
  statistic           = "Sum"
  threshold           = "5"
  alarm_description   = "High error rate detected"

  dimensions = {
    LoadBalancer = aws_lb.dbi_agents.arn_suffix
  }
}

# Alert: Supervisor Agent Cost Control
resource "aws_cloudwatch_metric_alarm" "supervisor_high_cost" {
  alarm_name          = "dbi-agents-supervisor-high-cost-${terraform.workspace}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "InputTokenCount"
  namespace           = "AWS/Bedrock"
  period              = "3600"
  statistic           = "Sum"
  threshold           = "200000"  # 200K tokens per hour
  alarm_description   = "High Supervisor Agent token usage"

  dimensions = {
    ModelId = "eu.anthropic.claude-3-haiku-20240307-v1:0"
  }

  tags = {
    Name        = "dbi-agents-supervisor-high-cost-${terraform.workspace}"
    Environment = terraform.workspace
    BusinessContext = "Agent Coordination"
  }
}

# Alert: ACRA/DBI Agents Cost Control
resource "aws_cloudwatch_metric_alarm" "agents_high_cost" {
  alarm_name          = "dbi-agents-sonnet-high-cost-${terraform.workspace}"
  comparison_operator = "GreaterThanThreshold"
  evaluation_periods  = "1"
  metric_name         = "InputTokenCount"
  namespace           = "AWS/Bedrock"
  period              = "3600"
  statistic           = "Sum"
  threshold           = "500000"  # 500K tokens per hour
  alarm_description   = "High ACRA/DBI Agents token usage"

  dimensions = {
    ModelId = "eu.anthropic.claude-sonnet-4-20250514-v1:0"
  }

  tags = {
    Name        = "dbi-agents-sonnet-high-cost-${terraform.workspace}"
    Environment = terraform.workspace
    BusinessContext = "Survey Analysis and Compliance"
  }
}

