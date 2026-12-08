environment = "prod"
aws_region  = "eu-central-1"

instance_type  = "t3.micro"
asg_min_size   = 2
asg_max_size   = 6
asg_cpu_target = 60

db_instance_class        = "db.t3.micro"
db_multi_az              = false
db_backup_retention_days = 7
db_skip_final_snapshot   = false
