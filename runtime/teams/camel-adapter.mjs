/** CAMEL 适配器占位：接口与 CrewAI 一致，未安装时明确返回不可用。 */
export function createCamelRunner({ exec, python = 'python3', script = '/root/team/camel_runner.py' } = {}) {
  if (typeof exec !== 'function') throw new TypeError('createCamelRunner: exec required');
  return async () => ({ ok: false, code: 'camel_unavailable', error: 'CAMEL adapter is optional and not installed' });
}
