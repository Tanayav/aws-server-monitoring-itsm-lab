#!/bin/bash

LOG_FILE="/home/ubuntu/ism-monitoring/server_health.log"
TOPIC_ARN="arn:aws:sns:ap-south-1:<YOUR-AWS-ACCOUNT-ID>:ISM-Server-Alerts"
TIMESTAMP=$(date "+%Y-%m-%d %H:%M:%S")

CPU_USAGE=$(top -bn1 | grep "Cpu(s)" | awk '{print $2 + $4}')
MEM_USAGE=$(free -m | awk 'NR==2{printf "%.2f", $3*100/$2 }')
DISK_USAGE=$(df -h / | awk 'NR==2{print $5}' | tr -d '%')
APACHE_STATUS=$(systemctl is-active apache2)

echo "[$TIMESTAMP] CPU: ${CPU_USAGE}% | Memory: ${MEM_USAGE}% | Disk: ${DISK_USAGE}% | Apache: ${APACHE_STATUS}" >> $LOG_FILE

if [ "$APACHE_STATUS" != "active" ]; then
    MSG="CRITICAL ALERT [$TIMESTAMP]: Apache service is DOWN on ISM-Server!"
    echo "$MSG" >> $LOG_FILE
    python3 -c "import boto3; boto3.client('sns', region_name='ap-south-1').publish(TopicArn='$TOPIC_ARN', Subject='CRITICAL ALERT: Apache Down', Message='$MSG')"
fi

if [ "$DISK_USAGE" -ge 80 ]; then
    MSG="WARNING ALERT [$TIMESTAMP]: Root disk usage reached ${DISK_USAGE}% on ISM-Server!"
    echo "$MSG" >> $LOG_FILE
    python3 -c "import boto3; boto3.client('sns', region_name='ap-south-1').publish(TopicArn='$TOPIC_ARN', Subject='WARNING ALERT: Disk Usage High', Message='$MSG')"
fi
