export interface VerificationCheckLike {
  name?: string;
  exitCode?: number;
}

export interface DoneSignal {
  taskId: string;
  status: 'completed' | 'failed' | 'timeout' | 'pass' | 'fail';
  completedAt: string;
  summary?: string;
  verification?: {
    checks?: VerificationCheckLike[];
    errors?: unknown[];
    errorCount?: number;
  } | string;
  verificationOutput?: string;
  issues?: unknown[];
  errors?: unknown[];
  error?: string;
  fixesApplied?: number;
}

export interface StructuredIssue {
  id: string;
  severity: string;
  file: string;
  line: number;
  desc: string;
}

export type ParsedSignalStatus = 'pass' | 'fail' | 'timeout';

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === 'object' && value !== null;
}

function normalizeStatus(status: string): ParsedSignalStatus {
  const normalized = status.trim().toLowerCase();
  if (normalized === 'timeout' || normalized === 'timed_out') return 'timeout';
  if (normalized === 'failed' || normalized === 'fail' || normalized === 'error') return 'fail';
  return 'pass';
}

function toStringSafe(value: unknown, fallback: string): string {
  return typeof value === 'string' && value.trim().length > 0 ? value.trim() : fallback;
}

function toLineNumber(value: unknown): number {
  return typeof value === 'number' && Number.isFinite(value) && value > 0
    ? Math.floor(value)
    : 0;
}

function countTextErrors(text: string): number {
  const matches = text.match(/\b(error|failed|fail)\b/gi);
  return matches ? matches.length : 0;
}

function countVerificationErrors(signal: DoneSignal): number {
  const verification = signal.verification;
  if (typeof verification === 'string') {
    return countTextErrors(verification);
  }

  if (!isRecord(verification)) {
    if (typeof signal.verificationOutput === 'string') {
      return countTextErrors(signal.verificationOutput);
    }
    return 0;
  }

  if (typeof verification.errorCount === 'number' && Number.isFinite(verification.errorCount)) {
    return Math.max(0, Math.floor(verification.errorCount));
  }

  const checks = Array.isArray(verification.checks) ? verification.checks : [];
  if (checks.length > 0) {
    return checks.reduce((count, check) => {
      const exitCode = isRecord(check) ? check.exitCode : undefined;
      return count + (typeof exitCode === 'number' && exitCode !== 0 ? 1 : 0);
    }, 0);
  }

  const errors = Array.isArray(verification.errors) ? verification.errors : [];
  if (errors.length > 0) {
    return errors.length;
  }

  if (typeof signal.verificationOutput === 'string') {
    return countTextErrors(signal.verificationOutput);
  }

  return 0;
}

function issueCount(signal: DoneSignal): number {
  if (Array.isArray(signal.issues) && signal.issues.length > 0) {
    return signal.issues.length;
  }

  if (Array.isArray(signal.errors) && signal.errors.length > 0) {
    return signal.errors.length;
  }

  if (typeof signal.error === 'string' && signal.error.trim().length > 0) {
    return 1;
  }

  return countVerificationErrors(signal);
}

function compactSummary(summary: string): string {
  return summary.replace(/\s+/g, ' ').trim();
}

export function parseDoneSignal(jsonStr: string): DoneSignal | null {
  try {
    const parsed = JSON.parse(jsonStr) as unknown;
    if (!isRecord(parsed)) return null;

    const taskId = parsed.taskId;
    const status = parsed.status;
    const completedAt = parsed.completedAt;

    if (typeof taskId !== 'string' || taskId.trim().length === 0) return null;
    if (typeof status !== 'string' || status.trim().length === 0) return null;
    if (typeof completedAt !== 'string' || completedAt.trim().length === 0) return null;

    return parsed as unknown as DoneSignal;
  } catch {
    return null;
  }
}

export function structureIssues(issues: unknown[]): StructuredIssue[] {
  if (!Array.isArray(issues)) return [];

  return issues.map((issue, index) => {
    const issueObj = isRecord(issue) ? issue : {};

    const location = isRecord(issueObj.location) ? issueObj.location : {};
    const lineValue = issueObj.line ?? issueObj.lineNumber ?? location.line;

    return {
      id: toStringSafe(issueObj.id ?? issueObj.code ?? issueObj.ruleId, `issue-${index + 1}`),
      severity: toStringSafe(issueObj.severity ?? issueObj.level, 'unknown'),
      file: toStringSafe(issueObj.file ?? issueObj.path ?? issueObj.filename, 'unknown'),
      line: toLineNumber(lineValue),
      desc: toStringSafe(issueObj.desc ?? issueObj.description ?? issueObj.message, 'No description provided'),
    };
  });
}

export function summarizeDoneSignal(signal: DoneSignal): {
  status: ParsedSignalStatus;
  errorCount: number;
  summary: string;
} {
  const errors = issueCount(signal);
  const normalizedStatus = normalizeStatus(signal.status);
  const status: ParsedSignalStatus = normalizedStatus === 'pass' && errors > 0 ? 'fail' : normalizedStatus;

  if (typeof signal.summary === 'string' && signal.summary.trim().length > 0) {
    return {
      status,
      errorCount: errors,
      summary: compactSummary(signal.summary),
    };
  }

  const fixesApplied = typeof signal.fixesApplied === 'number' && Number.isFinite(signal.fixesApplied)
    ? Math.max(0, Math.floor(signal.fixesApplied))
    : undefined;

  if (status === 'timeout') {
    return {
      status,
      errorCount: errors,
      summary: 'Timed out waiting for completion signal',
    };
  }

  if (errors === 0) {
    if (typeof fixesApplied === 'number') {
      return {
        status,
        errorCount: 0,
        summary: `${fixesApplied} fixes applied, 0 issues remaining`,
      };
    }

    return {
      status,
      errorCount: 0,
      summary: 'Completed with no remaining issues',
    };
  }

  if (typeof fixesApplied === 'number') {
    return {
      status,
      errorCount: errors,
      summary: `${fixesApplied} fixes applied, ${errors} issues remaining`,
    };
  }

  return {
    status,
    errorCount: errors,
    summary: `${errors} issues remaining`,
  };
}
