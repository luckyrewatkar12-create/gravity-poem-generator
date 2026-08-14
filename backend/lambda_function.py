"""
Gravity Poem Generator — AWS Lambda Handler
Calls Amazon Bedrock Nova Lite model to generate a 4-line whimsical poem.
Also optionally stores submissions to DynamoDB.
"""

import json
import logging
import os
import re
import uuid
from datetime import datetime, timezone

import boto3
from botocore.exceptions import ClientError

# ── Logging ───────────────────────────────────────────────
logger = logging.getLogger()
logger.setLevel(logging.INFO)

# ── Config from environment variables ────────────────────
BEDROCK_REGION   = os.environ.get('BEDROCK_REGION', 'us-east-1')
MODEL_ID         = os.environ.get('MODEL_ID', 'amazon.nova-lite-v1:0')
DYNAMO_TABLE     = os.environ.get('DYNAMO_TABLE', '')          # optional
CORS_ORIGIN      = os.environ.get('CORS_ORIGIN', '*')
MAX_TOPIC_LENGTH = 60

# ── AWS clients (initialised outside handler for reuse) ──
bedrock = boto3.client('bedrock-runtime', region_name=BEDROCK_REGION)
dynamo  = boto3.resource('dynamodb', region_name=BEDROCK_REGION) if DYNAMO_TABLE else None
table   = dynamo.Table(DYNAMO_TABLE) if dynamo else None


# ── CORS helper ───────────────────────────────────────────
def _cors_headers():
    return {
        'Access-Control-Allow-Origin':  CORS_ORIGIN,
        'Access-Control-Allow-Methods': 'POST, OPTIONS',
        'Access-Control-Allow-Headers': 'Content-Type',
        'Content-Type':                 'application/json',
    }


def _response(status_code: int, body: dict) -> dict:
    return {
        'statusCode': status_code,
        'headers':    _cors_headers(),
        'body':       json.dumps(body),
    }


# ── Input validation ──────────────────────────────────────
def _validate_topic(raw: str) -> str:
    """Strip, limit length, remove control characters."""
    topic = re.sub(r'[\x00-\x1f\x7f]', '', raw).strip()
    if not topic:
        raise ValueError('Topic cannot be empty.')
    if len(topic) > MAX_TOPIC_LENGTH:
        raise ValueError(f'Topic must be {MAX_TOPIC_LENGTH} characters or fewer.')
    return topic


# ── Bedrock prompt builder ────────────────────────────────
def _build_prompt(topic: str) -> str:
    return (
        f"You are a whimsical, playful poet who writes short poems with vivid imagery and a sense of wonder. "
        f"Write exactly 4 lines of poetry inspired by the theme or word: \"{topic}\". "
        f"Rules:\n"
        f"- Each line must be unique and imaginative.\n"
        f"- Use metaphor, humor, or surreal imagery.\n"
        f"- Keep each line under 12 words.\n"
        f"- Do NOT include a title, line numbers, or any extra explanation.\n"
        f"- Output ONLY the 4 poem lines, one per line, nothing else."
    )


# ── Call Bedrock Nova ────────────────────────────────────
def _invoke_bedrock(topic: str) -> list[str]:
    prompt = _build_prompt(topic)

    # Amazon Nova uses the Converse API
    response = bedrock.converse(
        modelId=MODEL_ID,
        messages=[
            {
                'role': 'user',
                'content': [{'text': prompt}],
            }
        ],
        inferenceConfig={
            'maxTokens': 256,
            'temperature': 0.92,
            'topP': 0.95,
        },
    )

    raw_text = response['output']['message']['content'][0]['text'].strip()
    logger.info('Bedrock raw response: %s', raw_text)

    # Split into lines and clean
    lines = [
        line.strip().lstrip('0123456789.-) ').strip()
        for line in raw_text.splitlines()
        if line.strip()
    ]

    # Keep only the first 4 non-empty lines
    lines = [l for l in lines if l][:4]

    if len(lines) < 2:
        raise RuntimeError('Model returned fewer than 2 poem lines.')

    return lines


# ── Optional DynamoDB save ────────────────────────────────
def _save_to_dynamo(topic: str, lines: list[str]):
    if not table:
        return
    try:
        table.put_item(Item={
            'id':        str(uuid.uuid4()),
            'topic':     topic,
            'poem':      '\n'.join(lines),
            'createdAt': datetime.now(timezone.utc).isoformat(),
        })
    except ClientError as exc:
        # Non-fatal — log but don't fail the request
        logger.warning('DynamoDB write failed: %s', exc.response['Error']['Message'])


# ── Lambda handler ────────────────────────────────────────
def handler(event, context):
    logger.info('Event: %s', json.dumps(event))

    # Handle CORS pre-flight
    if event.get('httpMethod') == 'OPTIONS':
        return _response(200, {'message': 'ok'})

    # Parse body
    try:
        body = json.loads(event.get('body') or '{}')
    except json.JSONDecodeError:
        return _response(400, {'error': 'Invalid JSON in request body.'})

    raw_topic = body.get('topic', '').strip()

    # Validate
    try:
        topic = _validate_topic(raw_topic)
    except ValueError as exc:
        return _response(400, {'error': str(exc)})

    # Generate poem
    try:
        lines = _invoke_bedrock(topic)
    except bedrock.exceptions.ThrottlingException:
        return _response(429, {'error': 'Too many requests — please wait a moment and try again.'})
    except bedrock.exceptions.ValidationException as exc:
        logger.error('Bedrock validation error: %s', exc)
        return _response(400, {'error': 'The model could not process that topic. Try a different word.'})
    except ClientError as exc:
        logger.error('Bedrock client error: %s', exc)
        return _response(502, {'error': 'Poetry engine error. Please try again.'})
    except RuntimeError as exc:
        logger.warning('Poem parse error: %s', exc)
        return _response(500, {'error': str(exc)})
    except Exception as exc:  # pylint: disable=broad-except
        logger.exception('Unexpected error: %s', exc)
        return _response(500, {'error': 'An unexpected error occurred.'})

    # Optionally persist
    _save_to_dynamo(topic, lines)

    return _response(200, {
        'topic': topic,
        'lines': lines,
        'poem':  '\n'.join(lines),
    })
