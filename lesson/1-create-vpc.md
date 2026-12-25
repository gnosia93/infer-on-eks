로컬 PC 에서 워크샵을 다운로드 받는다.  
```
cd ~
git clone https://github.com/gnosia93/infer-on-eks.git
cd ~/infer-on-eks
```

## vpc 생성 ##
```
export AWS_REGION="ap-northeast-2"
export KEYPAIR_NAME="aws-kp-2"
cd ~/infer-on-eks
pwd

MY_IP="$(curl -s https://checkip.amazonaws.com)""/32"
echo ${MY_IP}

sed -i.bak "s|\${MY_IP}|$MY_IP|g" $(pwd)/cf/inf-vpc.yaml && rm -f $(pwd)/cf/inf-vpc.yaml.bak   # -i.bak 형식은 macOS(BSD)와 Linux(GNU) sed 모두에서 동작
```
vpc 를 생성한다.
```
aws cloudformation create-stack \
  --region ${AWS_REGION} \
  --stack-name infer-on-eks \
  --template-body file://$(pwd)/cf/inf-vpc.yaml \
  --parameters ParameterKey=KeyPairName,ParameterValue=${KEYPAIR_NAME} \
  --capabilities CAPABILITY_NAMED_IAM \
  --tags Key=Project,Value=infer-on-eks
```
vpc 생성 진행 과정을 조회하고 완료될때 까지 대기한다. 
```
aws cloudformation describe-stacks --region ${AWS_REGION} --stack-name infer-on-eks --query "Stacks[0].StackStatus"
```

생성 결과를 출력한다. 
```
OUTPUT=$(aws cloudformation describe-stacks --region ${AWS_REGION} \
  --stack-name infer-on-eks \
  --query "Stacks[0].Outputs[?OutputKey=='X86VsCode'].\
  {Name: OutputKey, Value: OutputValue}" \
  --output table)
echo "${OUTPUT}"
```
[결과]
```
-------------------------------------------------------------------------------------------
|                                     DescribeStacks                                      |
+----------------+------------------------------------------------------------------------+
|      Name      |                                 Value                                  |
+----------------+------------------------------------------------------------------------+
|  X86VsCode     |  http://ec2-54-180-202-252.ap-northeast-2.compute.amazonaws.com:9090   |
+----------------+------------------------------------------------------------------------+
```

## vpc 삭제하기 ##
```
aws cloudformation delete-stack --region ${AWS_REGION} --stack-name infer-on-eks
```
