# -----------------------------------------
# IAM Role for ECS Task Execution
# -----------------------------------------


resource "aws_iam_role_policy" "iam-role-policy-ecs-task-execution" {
  name = "ecs-task-execution"
  role = aws_iam_role.iam-role-ecs-task-execution.id

  # Terraform's "jsonencode" function converts a
  # Terraform expression result to valid JSON syntax.
  policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = [
          "logs:CreateLogStream",
          "logs:CreateLogGroup",
          "logs:PutLogEvents",
        ]
        Effect   = "Allow"
        Resource = "*"
      },
    ]
  })
}

resource "aws_iam_role" "iam-role-ecs-task-execution" {
  name = "ecsTaskExecutionRole"

  assume_role_policy = jsonencode({
    Version = "2012-10-17"
    Statement = [
      {
        Action = "sts:AssumeRole"
        Effect = "Allow"
        Principal = {
          Service = "ecs-tasks.amazonaws.com"
        }
      }
    ]
  })
}

# -----------------------------------------
# VPC and Networking Resources
# -----------------------------------------

module "vpc" {
  source  ="terraform-aws-modules/vpc/aws"
  version = "5.4.0"

  name = "${var.project_name}-${var.env}-vpc"
  cidr  = "10.0.0.0/16"

  azs = ["us-east-2a", "us-east-2b"]
  public_subnets = ["10.0.1.0/24", "10.0.2.0/24"]
  private_subnets = ["10.0.3.0/24"]

  private_subnet_tags         = { Name = "${var.project_name}-${var.env}-private-subnet" }
  public_subnet_tags          = { Name = "${var.project_name}-${var.env}-public-subnet" }
  default_security_group_tags = { Name = "${var.project_name}-${var.env}-default-sg" }

  tags = {
    Name = "${var.project_name}-${var.env}-vpc"
  }
}

# Security Group for ECS Tasks
resource "aws_security_group" "ecs_task_sg" {
  name        = "${var.project_name}-${var.env}-ecs-task-sg"
  vpc_id     = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }
  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# Security Group for ALB
resource "aws_security_group" "ecs_alb_sg" {
  name        = "${var.project_name}-${var.env}-alb-sg"
  vpc_id     = module.vpc.vpc_id

  ingress {
    from_port   = 80
    to_port     = 80
    protocol    = "tcp"
    cidr_blocks = ["0.0.0.0/0"]
  }

  egress {
    from_port   = 0
    to_port     = 0
    protocol    = "-1"
    cidr_blocks = ["0.0.0.0/0"]
  }
}

# -----------------------------------------
# CloudWatch
# -----------------------------------------

# CloudWatch Log Group
resource "aws_cloudwatch_log_group" "ecs-log-group" {
  name              = "/ecs/${var.project_name}-${var.env}-task-definition"
  retention_in_days = 1
}

# -----------------------------------------
# ECS
# -----------------------------------------

# ECS cluster
resource "aws_ecs_cluster" "ecs-cluster" {
  name = "${var.project_name}-${var.env}-cluster"
}

# ECS Task Definition
resource "aws_ecs_task_definition" "ecs-task" {
  family                   = "${var.project_name}-${var.env}-task-definition"
  network_mode             = "awsvpc"
  requires_compatibilities = ["FARGATE"]
  cpu                      = var.cpu
  memory                   = var.memory
  execution_role_arn       = aws_iam_role.iam-role-ecs-task-execution.arn
  task_role_arn            = aws_iam_role.iam-role-ecs-task-execution.arn

  container_definitions = jsonencode([
    {
      name      = "${var.project_name}-${var.env}-container"
      image     = "nginx:latest"
      essential = true
      portMappings = [
        {
          containerPort = 80
          hostPort      = 80
          protocol      = "tcp"
          appProtocol   = "http"
        }
      ]

    # environmentFiles = [
    #     {
    #       value = var.s3_env_vars_file_arn # fazer o upload do arquivo para o S3 e definir a ARN aqui
    #       type  = "s3"
    #     }
    # ]

      logConfiguration = {
        logDriver = "awslogs"
        options = {
          "awslogs-create-group" = "true"
          "awslogs-group"         = aws_cloudwatch_log_group.ecs-log-group.name
          "awslogs-region"        = var.aws_region
          "awslogs-stream-prefix" = "ecs"
        }
      }
    }
  ])
}

# ECS Service
resource "aws_ecs_service" "ecs-service" {
  name            = "${var.project_name}-${var.env}-service"
  cluster         = aws_ecs_cluster.ecs-cluster.id
  task_definition = aws_ecs_task_definition.ecs-task.arn
  desired_count   = 1
  launch_type     = "FARGATE"

  network_configuration {
    assign_public_ip = true
    subnets         = [module.vpc.public_subnets[0]]
    security_groups = [aws_security_group.ecs_task_sg.id]
  }

  health_check_grace_period_seconds = 0
  load_balancer {
    target_group_arn = aws_lb_target_group.ecs-target-group.arn
    container_name   = "${var.project_name}-${var.env}-container"
    container_port   = 80
  }
}

# -----------------------------------------
# Load Balancer
# -----------------------------------------

# Application Load Balancer
resource "aws_lb" "ecs-alb" {
  name               = "${var.project_name}-${var.env}-alb"
  internal           = false
  load_balancer_type = "application"
  security_groups    = [aws_security_group.ecs_alb_sg.id]
  subnets            = [module.vpc.public_subnets[0], module.vpc.public_subnets[1]]
}

# ALB Target Group
resource "aws_lb_target_group" "ecs-target-group" {
  name     = "${var.project_name}-${var.env}-tg"
  port     = 80
  protocol = "HTTP"
  target_type = "ip"
  vpc_id   = module.vpc.vpc_id

  health_check {
    path                = var.health_check_path
    interval            = 30
    timeout             = 5
    healthy_threshold   = 5
    unhealthy_threshold = 2
    matcher             = "200-299"
    protocol            = "HTTP"
  }
}

# ALB Listener
resource "aws_lb_listener" "ecs-alb-listener" {
  load_balancer_arn = aws_lb.ecs-alb.arn
  port              = 80
  protocol          = "HTTP"

  default_action {
    type             = "forward"
    target_group_arn = aws_lb_target_group.ecs-target-group.arn
  }
}
