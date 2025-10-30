# Provider Configuration
terraform {
  required_providers {
    aws = {
      source  = "hashicorp/aws"
      version = "~> 5.0"
    }
  }
}

provider "aws" {
  region = var.region_name
}

# Create SQS
resource "aws_sqs_queue" "businesses_queue" {
  name = "${var.environment}-businesses_queue"
  delay_seconds             = 0
  max_message_size          = 262144
  message_retention_seconds = 86400
  receive_wait_time_seconds = 20
  visibility_timeout_seconds = 930
}

# Create Bucket
resource "aws_s3_bucket" "businesses_bucket" {
  bucket        = "${var.environment}-businesses-bucket"
  acl           = "private"
  force_destroy = true
}

# Create DynamoDB
resource "aws_dynamodb_table" "businesses_table" {
  name         = "${var.environment}-businesses_table"
  hash_key     = "job_id"
  billing_mode = "PAY_PER_REQUEST"
  
  attribute {
    name = "job_id"
    type = "S"
  }
}

# Create Lambda layer
data "archive_file" "lambda_layer_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../lambda_layer"
  output_path = "${path.module}/lambda_layer.zip"
  excludes    = [".venv", "__pycache__", ".pytest_cache", ".git"]
}

resource "aws_s3_object" "lambda_layer_zip" {
  bucket = aws_s3_bucket.businesses_bucket.bucket
  key    = "lambda_layer.zip"
  source = data.archive_file.lambda_layer_zip.output_path
  acl    = "private"
  etag   = data.archive_file.lambda_layer_zip.output_md5
  depends_on = [
    aws_s3_bucket.businesses_bucket,
    data.archive_file.lambda_layer_zip
  ]
}

resource "aws_lambda_layer_version" "lambda_layer" {
  layer_name         = "lambda_layer"
  description        = "Shared libraries for my Lambda"
  s3_bucket          = aws_s3_bucket.businesses_bucket.bucket
  s3_key             = aws_s3_object.lambda_layer_zip.key
  source_code_hash   = data.archive_file.lambda_layer_zip.output_base64sha256
  depends_on         = [aws_s3_object.lambda_layer_zip]
}

# Create Lambda businesses
data "archive_file" "businesses_lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../businesses_lambda"
  output_path = "${path.module}/businesses_lambda.zip"
  excludes    = [".venv", "__pycache__", ".pytest_cache", ".git"]
}

resource "aws_s3_object" "businesses_lambda_zip" {
  bucket = aws_s3_bucket.businesses_bucket.bucket
  key    = "businesses_lambda.zip"
  source = data.archive_file.businesses_lambda_zip.output_path
  acl    = "private"
  etag   = data.archive_file.businesses_lambda_zip.output_md5
  depends_on = [
    aws_s3_bucket.businesses_bucket,
    data.archive_file.businesses_lambda_zip
  ]
}

resource "aws_lambda_function" "businesses_lambda" {
  function_name    = "businesses_lambda_function"
  role             = aws_iam_role.lambda_execution_role.arn
  handler          = "main.lambda_handler"
  runtime          = "python3.9"
  timeout          = 200
  s3_bucket        = aws_s3_bucket.businesses_bucket.bucket
  s3_key           = aws_s3_object.businesses_lambda_zip.key
  layers           = [aws_lambda_layer_version.lambda_layer.arn]
  reserved_concurrent_executions = 5
  environment {
    variables = {
      SQS_QUEUE_URL         = aws_sqs_queue.businesses_queue.url
      S3_BUCKET_NAME        = aws_s3_bucket.businesses_bucket.bucket
      DYNAMODB_TABLE_NAME   = aws_dynamodb_table.businesses_table.name
      REGION_NAME           = var.region_name
      AGENT_ID              = var.agent_id
      AGENT_ALIAS_ID        = var.agent_alias_id
      GOOGLE_API_KEY        = var.google_api_key
      GOOGLE_SEARCH_ENGINE_ID = var.google_search_engine_id
    }
  }
  source_code_hash = aws_s3_object.businesses_lambda_zip.etag
  depends_on = [
    aws_s3_object.businesses_lambda_zip
  ]
}

# Create Lambda businesses API
data "archive_file" "businesses_api_lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/../businesses_api_lambda"
  output_path = "${path.module}/businesses_api_lambda.zip"
  excludes    = [".venv", "__pycache__", ".pytest_cache", ".git"]
}

resource "aws_s3_object" "businesses_api_lambda_zip" {
  bucket = aws_s3_bucket.businesses_bucket.bucket
  key    = "businesses_api_lambda.zip"
  source = data.archive_file.businesses_api_lambda_zip.output_path
  acl    = "private"
  etag   = data.archive_file.businesses_api_lambda_zip.output_md5
  depends_on = [
    aws_s3_bucket.businesses_bucket,
    data.archive_file.businesses_api_lambda_zip
  ]
}

resource "aws_lambda_function" "businesses_api_lambda" {
  function_name    = "businesses_api_lambda_function"
  role             = aws_iam_role.lambda_execution_role.arn
  handler          = "main.lambda_handler"
  runtime          = "python3.9"
  timeout          = 60
  s3_bucket        = aws_s3_bucket.businesses_bucket.bucket
  s3_key           = aws_s3_object.businesses_api_lambda_zip.key
  layers           = [aws_lambda_layer_version.lambda_layer.arn]
  reserved_concurrent_executions = 1
  environment {
    variables = {
      ROOT_PATH             = "/dev/"  # Fixed formatting
      SQS_QUEUE_URL         = aws_sqs_queue.businesses_queue.url
      S3_BUCKET_NAME        = aws_s3_bucket.businesses_bucket.bucket
      DYNAMODB_TABLE_NAME   = aws_dynamodb_table.businesses_table.name
      REGION_NAME           = var.region_name
      AGENT_ID              = var.agent_id
      AGENT_ALIAS_ID        = var.agent_alias_id
      GOOGLE_API_KEY        = var.google_api_key
      GOOGLE_SEARCH_ENGINE_ID = var.google_search_engine_id
    }
  }
  source_code_hash = aws_s3_object.businesses_api_lambda_zip.etag
  depends_on = [
    aws_s3_object.businesses_api_lambda_zip
  ]
}

# Create API Gateway
resource "aws_api_gateway_rest_api" "businesses_api_gateway" {
  name        = "businesses-api-gateway"
  description = "API for retrieving businesses"
}

resource "aws_api_gateway_resource" "proxy_resource" {
  rest_api_id = aws_api_gateway_rest_api.businesses_api_gateway.id
  parent_id   = aws_api_gateway_rest_api.businesses_api_gateway.root_resource_id
  path_part   = "{proxy+}"
}

resource "aws_api_gateway_method" "proxy_method" {
  rest_api_id   = aws_api_gateway_rest_api.businesses_api_gateway.id
  resource_id   = aws_api_gateway_resource.proxy_resource.id
  http_method   = "ANY"
  authorization = "NONE"
}

resource "aws_api_gateway_integration" "businesses_api_gateway_integration" {
  rest_api_id             = aws_api_gateway_rest_api.businesses_api_gateway.id
  resource_id             = aws_api_gateway_resource.proxy_resource.id
  http_method             = aws_api_gateway_method.proxy_method.http_method
  integration_http_method = "POST"
  type                    = "AWS_PROXY"
  uri                     = aws_lambda_function.businesses_api_lambda.invoke_arn
}

resource "aws_api_gateway_deployment" "businesses_api_gateway_deployment" {
  rest_api_id = aws_api_gateway_rest_api.businesses_api_gateway.id
  triggers = {
    redeployment = sha1(jsonencode([aws_api_gateway_integration.businesses_api_gateway_integration, var.environment]))
  }
  lifecycle {
    create_before_destroy = true
  }
  depends_on = [aws_api_gateway_integration.businesses_api_gateway_integration, aws_lambda_permission.businesses_api_gateway_lambda_permission]
}

resource "aws_api_gateway_stage" "dev_stage" {
  stage_name    = "dev"
  rest_api_id   = aws_api_gateway_rest_api.businesses_api_gateway.id
  deployment_id = aws_api_gateway_deployment.businesses_api_gateway_deployment.id
}

# Create Web ACL
resource "aws_wafv2_web_acl" "businesses_api_acl" {
  name        = "businesses-api-acl"
  description = "Web ACL for businesses api"
  scope       = "REGIONAL"
  default_action {
    allow {}
  }
  visibility_config {
    cloudwatch_metrics_enabled = false
    metric_name                = "businesses_api_acl_metric"
    sampled_requests_enabled   = false
  }
}

resource "aws_wafv2_web_acl_association" "waf_association" {
  resource_arn = "arn:aws:apigateway:${var.region_name}::/restapis/${aws_api_gateway_rest_api.businesses_api_gateway.id}/stages/${aws_api_gateway_stage.dev_stage.stage_name}"
  web_acl_arn  = aws_wafv2_web_acl.businesses_api_acl.arn
  depends_on   = [aws_api_gateway_stage.dev_stage]
}

# Allow Lambda triggers SQS/CloudWatch/DynamoDB and vice verse permissions
resource "aws_iam_role" "lambda_execution_role" {
  name               = "lambda_execution_role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action    = "sts:AssumeRole"
        Effect    = "Allow"
        Principal = {
          Service = "lambda.amazonaws.com"
        }
      }
    ]
  })
}

resource "aws_iam_role_policy" "lambda_execution_policy" {
  name = "lambda-execution-policy"
  role = aws_iam_role.lambda_execution_role.id
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "bedrock:InvokeAgent",
          "dynamodb:GetItem",
          "dynamodb:UpdateItem",
          "dynamodb:PutItem",
          "s3:PutObject",
          "s3:GetObject",
          "s3:ListBucket",
          "sqs:SendMessage",
          "sqs:ReceiveMessage",
          "sqs:DeleteMessage",
          "sqs:GetQueueAttributes",
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ]
        Effect = "Allow"
        Resource = "*"
      }
    ]
  })
}

resource "aws_lambda_permission" "businesses_api_gateway_lambda_permission" {
  statement_id  = "AllowAPIGatewayInvokeFastAPI"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.businesses_api_lambda.function_name
  principal     = "apigateway.amazonaws.com"
  source_arn    = "${aws_api_gateway_rest_api.businesses_api_gateway.execution_arn}/*/*/{proxy+}"
}

resource "aws_lambda_event_source_mapping" "sqs_event" {
  event_source_arn  = aws_sqs_queue.businesses_queue.arn
  function_name     = aws_lambda_function.businesses_lambda.arn
  batch_size        = 1
  enabled           = true
}

# Inputs
variable "environment" {
  description = "Deployment environment"
  type        = string
  default     = "dev"
}

variable "region_name" {
  description = "The AWS region name."
  type        = string
  default     = "us-west-2"
}

variable "agent_id" {
  description = "The Agent ID."
  type        = string
  default     = "M22EJ4MLR5"
}

variable "agent_alias_id" {
  description = "The Agent Alias ID."
  type        = string
  default     = "V6WPYZFJFV" # NovaProV1
#  default     = "XBPAZNAW4D" # SonnetV2
}

variable "google_api_key" {
  description = "Google API Key."
  type        = string
  default     = "AIzaSyBZyw-T-o6PuC9ZLhgzlPcpGMIx21C8aec"
}

variable "google_search_engine_id" {
  description = "Google Search Engine ID."
  type        = string
  default     = "245a3e2c7832542ba"
}

# Outputs
output "sqs_queue_url" {
  value = aws_sqs_queue.businesses_queue.url
}

output "s3_bucket_name" {
  value = aws_s3_bucket.businesses_bucket.bucket
}

output "dynamodb_table_name" {
  value = aws_dynamodb_table.businesses_table.name
}

output "api_gateway_invoke_url" {
  value = "${aws_api_gateway_stage.dev_stage.invoke_url}/docs"
}