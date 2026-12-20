// Shared thinking-mode and context-saving policy route. The two host plugins read
// the same DSH_HOME/context-policy.json, so writes are atomic and serialized here.
// No npm dependencies: the bridge can be loaded by file path.
import { randomBytes } from "node:crypto";
import { chmodSync, mkdirSync, readFileSync, renameSync, unlinkSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { basename, dirname, join } from "node:path";

const BASE = "/dsh-go/v1/context-policy";
const FILE = "context-policy.json";
const MAX_BODY = 16 * 1024;
const MESSAGES = Object.freeze({
  "invalid-policy": "上下文策略参数无效。",
  "method-not-allowed": "此接口不支持该请求方法。",
  "too-large": "请求体超过 16KB 限制。",
  "host-unavailable": "主机上下文策略服务暂不可用，请稍后重试。",
});

export const LEVELS = Object.freeze(["low", "medium", "high", "xhigh", "max"]);
export const DEFAULT_POLICY = Object.freeze({
  v: 1,
  thinking: Object.freeze({ enabled: true, level: "high" }),
  context: Object.freeze({ enabled: true, ratio: 0.65, retainRatio: 0.12 }),
});

const isObject = (value) => typeof value === "object" && value !== null && !Array.isArray(value);
const own = (object, key) => Object.hasOwn(object, key);
const invalid = (message) => Object.assign(new Error(message), { policyInvalid: true });

export function policyFilePath() {
  const home = process.env.DSH_HOME || join(homedir(), ".dsh");
  return join(home, FILE);
}

function defaults() {
  return {
    v: 1,
    thinking: { enabled: DEFAULT_POLICY.thinking.enabled, level: DEFAULT_POLICY.thinking.level },
    context: {
      enabled: DEFAULT_POLICY.context.enabled,
      ratio: DEFAULT_POLICY.context.ratio,
      retainRatio: DEFAULT_POLICY.context.retainRatio,
    },
  };
}

function validContext(context) {
  return typeof context.enabled === "boolean"
    && typeof context.ratio === "number" && Number.isFinite(context.ratio)
    && context.ratio >= 0.2 && context.ratio <= 0.9
    && typeof context.retainRatio === "number" && Number.isFinite(context.retainRatio)
    && context.retainRatio >= 0.05 && context.retainRatio <= 0.5
    && context.retainRatio < context.ratio;
}

/** Complete stored policy, or undefined when the file content is unusable. */
function parseStored(raw) {
  if (!isObject(raw)) return undefined;
  if (own(raw, "v") && raw.v !== 1) return undefined;
  if (!isObject(raw.thinking) || !isObject(raw.context)) return undefined;
  const { thinking, context } = raw;
  if (typeof thinking.enabled !== "boolean" || !LEVELS.includes(thinking.level)) return undefined;
  if (!validContext(context)) return undefined;
  const policy = {
    v: 1,
    thinking: { enabled: thinking.enabled, level: thinking.level },
    context: { enabled: context.enabled, ratio: context.ratio, retainRatio: context.retainRatio },
  };
  if (typeof raw.updatedAt === "string") policy.updatedAt = raw.updatedAt;
  return policy;
}

export function readPolicyFile(file = policyFilePath()) {
  try {
    return parseStored(JSON.parse(readFileSync(file, "utf8"))) ?? defaults();
  } catch {
    return defaults();
  }
}

export function writePolicyFile(policy, file = policyFilePath()) {
  const directory = dirname(file);
  mkdirSync(directory, { recursive: true });
  const temp = join(directory, `.${basename(file)}.${process.pid}.${randomBytes(6).toString("hex")}.tmp`);
  let pending = true;
  try {
    writeFileSync(temp, `${JSON.stringify(policy)}\n`, { encoding: "utf8", mode: 0o600, flag: "wx" });
    try { chmodSync(temp, 0o600); } catch {}
    renameSync(temp, file);
    pending = false;
  } finally {
    if (pending) { try { unlinkSync(temp); } catch {} }
  }
}

export function validatePolicyPatch(input) {
  if (!isObject(input)) throw invalid("请求体必须是 JSON 对象");
  const keys = Object.keys(input);
  if (keys.length === 0) throw invalid("请求体必须包含 thinking 或 context");
  for (const key of keys) {
    if (key !== "thinking" && key !== "context") throw invalid("请求包含未知字段");
  }
  const patch = {};
  if (own(input, "thinking")) {
    const thinking = input.thinking;
    if (!isObject(thinking)) throw invalid("thinking 必须是对象");
    const fields = Object.entries(thinking);
    if (fields.length === 0) throw invalid("thinking 至少包含 enabled 或 level");
    const next = {};
    for (const [key, value] of fields) {
      if (key === "enabled") {
        if (typeof value !== "boolean") throw invalid("thinking.enabled 必须是布尔值");
        next.enabled = value;
      } else if (key === "level") {
        if (typeof value !== "string" || !LEVELS.includes(value)) {
          throw invalid("thinking.level 必须是 low、medium、high、xhigh、max 之一");
        }
        next.level = value;
      } else {
        throw invalid("thinking 包含未知字段");
      }
    }
    patch.thinking = next;
  }
  if (own(input, "context")) {
    const context = input.context;
    if (!isObject(context)) throw invalid("context 必须是对象");
    const fields = Object.entries(context);
    if (fields.length === 0) throw invalid("context 至少包含 enabled、ratio 或 retainRatio");
    const next = {};
    for (const [key, value] of fields) {
      if (key === "enabled") {
        if (typeof value !== "boolean") throw invalid("context.enabled 必须是布尔值");
        next.enabled = value;
      } else if (key === "ratio") {
        if (typeof value !== "number" || !Number.isFinite(value) || value < 0.2 || value > 0.9) {
          throw invalid("context.ratio 必须是 [0.2, 0.9] 内的数字");
        }
        next.ratio = value;
      } else if (key === "retainRatio") {
        if (typeof value !== "number" || !Number.isFinite(value) || value < 0.05 || value > 0.5) {
          throw invalid("context.retainRatio 必须是 [0.05, 0.5] 内的数字");
        }
        next.retainRatio = value;
      } else {
        throw invalid("context 包含未知字段");
      }
    }
    patch.context = next;
  }
  return patch;
}

export function mergePolicy(current, patch) {
  const next = {
    v: 1,
    thinking: { enabled: current.thinking.enabled, level: current.thinking.level },
    context: { enabled: current.context.enabled, ratio: current.context.ratio, retainRatio: current.context.retainRatio },
  };
  if (patch.thinking) {
    if (own(patch.thinking, "enabled")) next.thinking.enabled = patch.thinking.enabled;
    if (own(patch.thinking, "level")) next.thinking.level = patch.thinking.level;
  }
  if (patch.context) {
    if (own(patch.context, "enabled")) next.context.enabled = patch.context.enabled;
    if (own(patch.context, "ratio")) next.context.ratio = patch.context.ratio;
    if (own(patch.context, "retainRatio")) next.context.retainRatio = patch.context.retainRatio;
  }
  if (!(next.context.retainRatio < next.context.ratio)) {
    throw invalid("context.retainRatio 必须小于 context.ratio");
  }
  return next;
}

function viewOf(policy) {
  const view = {
    v: 1,
    thinking: { enabled: policy.thinking.enabled, level: policy.thinking.level },
    context: { enabled: policy.context.enabled, ratio: policy.context.ratio, retainRatio: policy.context.retainRatio },
    levels: [...LEVELS],
  };
  if (typeof policy.updatedAt === "string") view.updatedAt = policy.updatedAt;
  return view;
}

const errorBody = (code, message) => ({ error: { code, message } });

export function contextPolicyUnavailable(req) {
  try {
    const path = new URL(req.url ?? "/", "http://dsh-go.invalid").pathname;
    if (path === BASE || path.startsWith(`${BASE}/`)) {
      return { v: 1, error: { code: "host-unavailable", message: MESSAGES["host-unavailable"] } };
    }
  } catch {}
  return undefined;
}

export function createContextPolicy(ctx, { readBody, send }) {
  let tail = Promise.resolve();
  // Read-merge-write runs one request at a time so concurrent partial updates never lose fields.
  const enqueue = (task) => {
    const run = tail.then(task, task);
    tail = run.then(() => undefined, () => undefined);
    return run;
  };
  const invalidMessage = (error) => `${MESSAGES["invalid-policy"]}（${error.message}）`;
  return {
    read: () => readPolicyFile(),
    async handle(req, res, path) {
      if (path !== BASE) return false;
      if (req.method === "GET") {
        send(res, 200, viewOf(readPolicyFile()));
        return true;
      }
      if (req.method !== "POST") {
        req.resume();
        send(res, 405, errorBody("method-not-allowed", MESSAGES["method-not-allowed"]));
        return true;
      }
      let raw;
      try {
        raw = await readBody(req, MAX_BODY);
      } catch (error) {
        if (error?.status === 413) send(res, 413, errorBody("too-large", MESSAGES["too-large"]));
        else send(res, 400, errorBody("invalid-policy", MESSAGES["invalid-policy"]));
        return true;
      }
      let patch;
      try {
        patch = validatePolicyPatch(JSON.parse(raw.toString("utf8")));
      } catch (error) {
        const detail = error?.policyInvalid ? error.message : "请求体不是有效的 JSON";
        send(res, 400, errorBody("invalid-policy", `${MESSAGES["invalid-policy"]}（${detail}）`));
        return true;
      }
      try {
        const policy = await enqueue(() => {
          const merged = mergePolicy(readPolicyFile(), patch);
          merged.updatedAt = new Date().toISOString();
          writePolicyFile(merged);
          return merged;
        });
        send(res, 200, viewOf(policy));
      } catch (error) {
        if (error?.policyInvalid) {
          send(res, 400, errorBody("invalid-policy", invalidMessage(error)));
          return true;
        }
        ctx?.logger?.warn?.(error);
        send(res, 503, { v: 1, error: { code: "host-unavailable", message: MESSAGES["host-unavailable"] } });
      }
      return true;
    },
  };
}
