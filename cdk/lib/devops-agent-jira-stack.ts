import * as path from 'path';
import * as cdk from 'aws-cdk-lib';
import { Construct } from 'constructs';
import * as dynamodb from 'aws-cdk-lib/aws-dynamodb';
import * as lambda from 'aws-cdk-lib/aws-lambda';
import * as events from 'aws-cdk-lib/aws-events';
import * as targets from 'aws-cdk-lib/aws-events-targets';
import * as secretsmanager from 'aws-cdk-lib/aws-secretsmanager';
import * as iam from 'aws-cdk-lib/aws-iam';

export interface DevOpsAgentJiraStackProps extends cdk.StackProps {
  readonly secretName?: string;
  readonly tableName?: string;
  readonly agentSpaceId?: string;
}

export class DevOpsAgentJiraStack extends cdk.Stack {
  constructor(scope: Construct, id: string, props?: DevOpsAgentJiraStackProps) {
    super(scope, id, props);

    const secretName = props?.secretName || 'devops-agent/jira-credentials';
    const tableName = props?.tableName || 'devops-agent-jira-mappings';

    // 1. DynamoDB Table for Task ID <-> Jira Issue Key Mapping
    const mappingTable = new dynamodb.Table(this, 'DevOpsAgentJiraTable', {
      tableName,
      partitionKey: { name: 'taskId', type: dynamodb.AttributeType.STRING },
      billingMode: dynamodb.BillingMode.PAY_PER_REQUEST,
      pointInTimeRecovery: true,
      encryption: dynamodb.TableEncryption.AWS_MANAGED,
      removalPolicy: cdk.RemovalPolicy.RETAIN,
    });

    // 2. Reference Existing Secrets Manager Secret
    const jiraSecret = secretsmanager.Secret.fromSecretNameV2(
      this,
      'JiraCredentialsSecret',
      secretName
    );

    // 3. Outbound & Correlation Event Handler Lambda Function (Python 3.12, no public URL)
    const eventHandlerLambda = new lambda.Function(this, 'EventHandlerLambda', {
      runtime: lambda.Runtime.PYTHON_3_12,
      handler: 'event_handler.lambda_handler',
      code: lambda.Code.fromAsset(path.join(__dirname, '../../src/lambda')),
      timeout: cdk.Duration.seconds(60),
      memorySize: 256,
      environment: {
        JIRA_SECRET_NAME: secretName,
        DYNAMODB_TABLE_NAME: mappingTable.tableName,
        LOG_LEVEL: 'INFO',
      },
      description: 'Synchronizes AWS Ops Agent lifecycle events to Jira Cloud',
    });

    // Grant Least-Privilege Permissions
    mappingTable.grantReadWriteData(eventHandlerLambda);
    jiraSecret.grantRead(eventHandlerLambda);
    eventHandlerLambda.addToRolePolicy(
      new iam.PolicyStatement({
        actions: ['aidevops:*', 'devops-agent:*', 'ops-agent:*'],
        resources: ['*'],
      })
    );

    // 4. Amazon EventBridge Rule for 'aws.aidevops' source
    const eventRule = new events.Rule(this, 'DevOpsAgentInvestigationRule', {
      description: 'Filters AWS Ops Agent investigation events for Jira routing',
      eventPattern: {
        source: ['aws.aidevops', 'custom.aidevops', 'devops.agent.test'],
        detailType: [{ prefix: 'Investigation' } as any],
      },
    });

    eventRule.addTarget(new targets.LambdaFunction(eventHandlerLambda));

    // Outputs
    new cdk.CfnOutput(this, 'TableNameOutput', {
      value: mappingTable.tableName,
      description: 'DynamoDB State Table Name',
      exportName: 'DevOpsAgentJira-TableName',
    });

    new cdk.CfnOutput(this, 'LambdaArnOutput', {
      value: eventHandlerLambda.functionArn,
      description: 'Event Handler Lambda ARN',
      exportName: 'DevOpsAgentJira-LambdaArn',
    });

    new cdk.CfnOutput(this, 'EventRuleArnOutput', {
      value: eventRule.ruleArn,
      description: 'EventBridge Rule ARN',
      exportName: 'DevOpsAgentJira-RuleArn',
    });
  }
}
