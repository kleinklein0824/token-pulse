import type { Context } from 'hono';
import { HTTPException } from 'hono/http-exception';
import type { ContentfulStatusCode } from 'hono/utils/http-status';
import type { ZodError } from 'zod';
import type { ApiErrorResponse } from '@token-pulse/shared';

export type ErrorCode =
  | 'unauthorized'
  | 'forbidden'
  | 'not_found'
  | 'webhook_not_found'
  | 'method_not_allowed'
  | 'conflict'
  | 'payload_too_large'
  | 'validation_error'
  | 'invalid_request'
  | 'rate_limited'
  | 'internal_error';

export class ApiError extends Error {
  readonly status: ContentfulStatusCode;
  readonly code: ErrorCode;
  readonly details?: unknown;

  constructor(status: ContentfulStatusCode, code: ErrorCode, message: string, details?: unknown) {
    super(message);
    this.name = 'ApiError';
    this.status = status;
    this.code = code;
    this.details = details;
  }
}

export function errorResponseBody(code: string, message: string, details?: unknown): ApiErrorResponse {
  const error: ApiErrorResponse['error'] = { code, message };
  if (details !== undefined) error.details = details;
  return { error };
}

export function zodIssueDetails(error: ZodError): Array<{ path: string; message: string; code?: string }> {
  return error.issues.map((issue) => ({
    path: issue.path.map((p) => String(p)).join('.'),
    message: issue.message,
    code: issue.code,
  }));
}

function statusToCode(status: number): ErrorCode {
  switch (status) {
    case 400:
      return 'invalid_request';
    case 401:
      return 'unauthorized';
    case 403:
      return 'forbidden';
    case 404:
      return 'not_found';
    case 405:
      return 'method_not_allowed';
    case 409:
      return 'conflict';
    case 413:
      return 'payload_too_large';
    case 422:
      return 'validation_error';
    case 429:
      return 'rate_limited';
    default:
      return 'internal_error';
  }
}

export function handleError(err: unknown, c: Context): Response {
  if (err instanceof ApiError) {
    return c.json(errorResponseBody(err.code, err.message, err.details), err.status);
  }
  if (err instanceof HTTPException) {
    const status = err.status;
    const code = statusToCode(status);
    return c.json(errorResponseBody(code, err.message || code), status);
  }
  const message = err instanceof Error ? err.message : String(err);
  console.error('[token-pulse] unhandled error:', message);
  return c.json(errorResponseBody('internal_error', 'Internal server error'), 500);
}
