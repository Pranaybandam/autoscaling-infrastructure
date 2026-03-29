resource "aws_launch_template" "web_lt" {
  name_prefix   = "web-template"
  image_id      = "ami-0ec10929233384c7f"
  instance_type = "t3.micro"
  key_name      = "mypemkey"

  network_interfaces {
    associate_public_ip_address = true
    security_groups             = [aws_security_group.sgw.id]
  }

  user_data = base64encode(<<EOF
#!/bin/bash
apt update -y
apt install -y apache2

cd /var/www/html/
rm -rf *

echo "Hi this is AutoScaling Server" > index.html

systemctl enable apache2
systemctl restart apache2
EOF
  )
}



resource "aws_vpc" "main" {
 cidr_block ="10.0.0.0/16"
tags={
 Name="my-vpc"
}
}

resource "aws_subnet" "subnet1" {
 vpc_id=aws_vpc.main.id
 cidr_block ="10.0.1.0/24"
 availability_zone="us-east-1a"
 map_public_ip_on_launch=true
}

resource "aws_subnet" "subnet2" {
 vpc_id=aws_vpc.main.id
 cidr_block ="10.0.2.0/24"
 availability_zone="us-east-1b"
 map_public_ip_on_launch=true
}

resource "aws_internet_gateway" "igw" {
 vpc_id=aws_vpc.main.id
}

resource "aws_route_table" "rt" {
 vpc_id =aws_vpc.main.id


 route {
 cidr_block="0.0.0.0/0"
 gateway_id=aws_internet_gateway.igw.id
}
}

resource "aws_route_table_association" "route1" {
 subnet_id=aws_subnet.subnet1.id
 route_table_id=aws_route_table.rt.id
}

resource "aws_route_table_association" "route2" {
 subnet_id=aws_subnet.subnet2.id
 route_table_id=aws_route_table.rt.id
}

resource "aws_security_group" "sgw"{
 vpc_id=aws_vpc.main.id


ingress {
 from_port=80
 to_port=80
 protocol="tcp"
 cidr_blocks=["0.0.0.0/0"]
 }
ingress {
 from_port=22
 to_port=22
 protocol="tcp"
 cidr_blocks=["0.0.0.0/0"]
}

egress {
 from_port=0
 to_port=0
 protocol="-1"
 cidr_blocks=["0.0.0.0/0"]
}
}

resource "aws_lb_target_group" "tgp" {
 name = "tgp-tf"
 port =80
 protocol="HTTP"
 vpc_id =aws_vpc.main.id

 health_check {
    path              = "/"
    healthy_threshold   = 3
    unhealthy_threshold = 5
    timeout             = 5
    interval            = 30
   }
}



resource "aws_lb" "alb" {
 name="tf-alb"
 load_balancer_type="application"
 security_groups=[aws_security_group.sgw.id]
 subnets=[aws_subnet.subnet1.id , aws_subnet.subnet2.id]
}

resource "aws_lb_listener" "listener" {
 load_balancer_arn=aws_lb.alb.arn
 port=80
 protocol="HTTP"

 default_action {
 type="forward"
 target_group_arn=aws_lb_target_group.tgp.arn
}
}
resource "aws_autoscaling_group" "web_asg" {
  name              = "terraform-asg"
  max_size          = 4
  min_size          = 2
  desired_capacity  = 2

  vpc_zone_identifier = [
    aws_subnet.subnet1.id,
    aws_subnet.subnet2.id
  ]

  target_group_arns = [aws_lb_target_group.tgp.arn]

  health_check_type         = "ELB"
  health_check_grace_period = 300

  launch_template {
    id      = aws_launch_template.web_lt.id
    version = "$Latest"
  }

  tag {
    key                 = "Name"
    value               = "asg-web-server"
    propagate_at_launch = true
  }
}

