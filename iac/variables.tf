variable "project_name" {
  description = "The name of the project"
  type        = string
  default     = "basic-web-application"
}

variable "env" {
  description = "The deployment environment (e.g., dev, prod)"
  type        = string
  default     = "prod"
}

variable "cpu" {
  description = "The number of CPU units to allocate to the task"
  type        = number
  default     = 256
}

variable "memory" {
  description = "The amount of memory (in MiB) to allocate to the task"
  type        = number
  default     = 512
}

variable "ecr_repository_url" {
  description = "The URL of the ECR repository containing the container image"
  type        = string
}

variable "aws_region" {
  description = "The AWS region to deploy the resources"
  type        = string
  default     = "us-west-2"
}

variable "aws_id" {
  description = "The AWS account ID"
  type        = string
}

variable "s3_env_vars_file_arn" {
  description = "The ARN of the S3 file containing environment variables"
  type        = string
}

variable "health_check_path" {
  description = "The path for the health check endpoint"
  type        = string
  default = "/"
}