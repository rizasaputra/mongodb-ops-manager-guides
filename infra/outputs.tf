output "ami" {
  description = "RHEL AMI used for the hosts."
  value       = "${data.aws_ami.rhel.id} (${data.aws_ami.rhel.name})"
}

output "hosts" {
  description = "Lab hosts with their AZ and addresses."
  value = {
    for name, i in aws_instance.host : name => {
      id         = i.id
      az         = i.availability_zone
      private_ip = i.private_ip
      public_ip  = i.public_ip
      public_dns = i.public_dns
    }
  }
}

output "ssh_commands" {
  description = "SSH command for each host. Replace <keyfile> with the path to your private key."
  value       = { for name, i in aws_instance.host : name => "ssh -i <keyfile> ec2-user@${i.public_ip}" }
}

output "console_url" {
  description = "Ops Manager console URL from your browser, once Ops Manager is installed."
  value       = "http://${aws_instance.host["opsmgr-1"].public_ip}:8080"
}
