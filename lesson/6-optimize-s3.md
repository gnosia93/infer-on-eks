S3 Express One Zone을 쓰려면 디렉터리 버킷을 만든다.
```
# 디렉터리 버킷을 둘 AZ ID (AZ 이름이 아닌 ID). S3 Express One Zone을 지원하는 AZ만 쓸 수 있습니다.
#   예: us-east-1 → use1-az4, use1-az5, use1-az6 / ap-northeast-2 → apne2-az3
export S3_AZ_ID="apne2-az3"

# 디렉터리 버킷 이름은 <기본 이름>--<AZ ID>--x-s3 형식이며, 전체 63자 이하여야 합니다
export BUCKET="${CLUSTER_NAME:?}-${AWS_ACCOUNT_ID:?}--${S3_AZ_ID:?}--x-s3"

# 버킷 생성 (디렉터리 버킷은 리전과 관계없이 LocationConstraint 대신 Location과 Bucket을 지정합니다)
aws s3api create-bucket \
  --bucket "$BUCKET" \
  --region "$AWS_REGION" \
  --create-bucket-configuration "Location={Type=AvailabilityZone,Name=${S3_AZ_ID}},Bucket={DataRedundancy=SingleAvailabilityZone,Type=Directory}"

# 생성 확인
aws s3api head-bucket --bucket "$BUCKET" --region "$AWS_REGION"
```
S3_AZ_ID는 쓰는 리전에 맞게 바꿔야 한다. 지원하는 AZ는 리전마다 정해져 있고, 서울 리전은 apne2-az3 하나뿐이다. apne2-az1, apne2-az2로 만들면 InvalidBucketName 오류가 난다.

AZ ID가 어느 AZ 이름에 해당하는지는 계정마다 다르므로 확인해 둔다. C1 VPC는 프라이빗 서브넷이 2a, 2b 두 곳에만 있어서, apne2-az3가 2c이면 GPU 노드를 버킷과 같은 AZ에 둘 수 없다(다른 AZ에서도 읽기는 된다).
```
aws ec2 describe-availability-zones --region "$AWS_REGION" \
  --query "AvailabilityZones[?ZoneId=='${S3_AZ_ID}'].ZoneName" --output text
aws ec2 describe-subnets --filters Name=vpc-id,Values="${VPC_ID}" Name=tag:Name,Values="IOE-priv-subnet-*" \
  --query 'Subnets[].[Tags[?Key==`Name`]|[0].Value, AvailabilityZone]' --output text
```

모델을 디렉터리 버킷에 복사한다. 디렉터리 버킷에는 `aws s3 sync`를 쓸 수 없으므로(Cannot use sync command with a directory bucket) `cp --recursive`를 쓴다.
```
export SRC_BUCKET="${CLUSTER_NAME:?}-${AWS_ACCOUNT_ID:?}"      # 4장의 범용 버킷
aws s3 cp --recursive \
  "s3://${SRC_BUCKET}/models/gemma-4-12B-it-FP8-Dynamic/" \
  "s3://${BUCKET}/models/gemma-4-12B-it-FP8-Dynamic/"
aws s3 ls "s3://${BUCKET}/models/gemma-4-12B-it-FP8-Dynamic/"
```

* Run:ai Model Streamer: 공식 문서([env-vars](https://github.com/run-ai/runai-model-streamer/blob/master/docs/src/env-vars.md))에는 디렉터리 버킷(S3 Express One Zone) 지원이 명시돼 있지 않지만, vLLM v0.33.0에서 `--load-format=runai_streamer`로 디렉터리 버킷의 모델을 읽는 것을 확인했다. 4장 Deployment의 모델 경로만 `s3://${BUCKET}/models/gemma-4-12B-it-FP8-Dynamic`로 바꾸면 된다.


* IAM 정책: 디렉터리 버킷은 s3: 액션 대신 s3express:CreateSession 하나로 객체 읽기와 목록 조회 권한을 준다.
  ARN 형식도 달라서 vLLM 파드 IAM 역할의 정책을 아래처럼 바꿔야 모델을 읽을 수 있다.
```
cat > gemma-s3express-policy.json <<EOF
{
  "Version": "2012-10-17",
  "Statement": [{
    "Effect": "Allow",
    "Action": "s3express:CreateSession",
    "Resource": "arn:aws:s3express:${AWS_REGION}:${AWS_ACCOUNT_ID}:bucket/${BUCKET}"
  }]
}
EOF

# 4장 IRSA 역할에 인라인 정책으로 붙인다
aws iam put-role-policy \
  --role-name "${CLUSTER_NAME}-gemma-s3-read" \
  --policy-name gemma-s3express \
  --policy-document file://gemma-s3express-policy.json
```

* GPU 노드 AZ: 버킷이 AZ 하나에만 있으니 GPU 노드도 같은 AZ에 둬야 지연이 가장 작다. (다른 AZ에서도 읽을 수는 있다) 

* VPC 엔드포인트: 노드가 프라이빗 서브넷에서 NAT를 통해 나간다면 com.amazonaws.<리전>.s3express 게이트웨이 엔드포인트를 추가한다. 이 엔드포인트는 기존 S3 게이트웨이 엔드포인트(com.amazonaws.<리전>.s3)와 별개라서, 추가하지 않으면 디렉터리 버킷 트래픽이 NAT를 사용한다.

> [!TIP]
>
> 옮기기 전에 지금 병목이 어디인지 먼저 확인하세요.
>
> env에 RUNAI_STREAMER_LOG_TO_STDERR=1을 넣고, [RunAI Streamer] Overall time to stream 줄에 찍힌 시간을 보세요. 이 값이 12초에 가까우면 전송이 병목이에요. 훨씬 짧으면 나머지는 vLLM 쪽 처리 시간이라 S3 Express 효과가 작아요.
> GPU 노드가 NAT 게이트웨이를 거쳐 S3에 접근하는지 확인하세요. S3 게이트웨이 VPC 엔드포인트가 없으면 NAT에서 막힐 수 있어요.
전송이 병목으로 확인되면 디렉터리 버킷에 모델을 복사하고 한 번 띄워서 두 시간을 비교하세요. 지금 버킷에서 청크를 2 GiB로 줄이고 concurrency를 8로 올려 보는 방법도 있어요. 이건 버킷을 옮기지 않고 해 볼 수 있어요.

### 측정 결과 ###
g6e.4xlarge, gemma-4-12B-it-FP8-Dynamic(약 13GB)에서 GPU 노드는 2a/2b, 디렉터리 버킷은 apne2-az3(2c)로 AZ가 다른 조건이다.

| 버킷 | Overall time to stream | Model loading |
|---|---|---|
| 범용 S3 (리전) | 8.44초 | 12.27초 |
| S3 Express One Zone (다른 AZ) | 8.12초 | 12.03초 |

차이는 약 0.3초다. 이 모델 크기에서는 전송 시간이 기동 시간(약 3분)에서 차지하는 비중이 작아서, 디렉터리 버킷으로 옮겨도 체감 효과가 거의 없다.

### 정리 ###
```
aws s3 rm --recursive "s3://${BUCKET}/"
aws s3api delete-bucket --bucket "${BUCKET}" --region "$AWS_REGION"
aws iam delete-role-policy --role-name "${CLUSTER_NAME}-gemma-s3-read" --policy-name gemma-s3express
```



