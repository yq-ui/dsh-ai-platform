#!/usr/bin/env python3
"""客体侧 CrewAI runner：从 stdin 读一行 JSON，向 stdout 写一行 JSON。
未安装 crewai 时返回 crewai_unavailable，调用方降级原生编排。"""
import json
import sys


def main() -> int:
    try:
        request = json.load(sys.stdin)
    except Exception:
        print(json.dumps({"ok": False, "code": "bad_request"}))
        return 2
    try:
        from crewai import Agent, Crew, Task  # type: ignore
    except Exception:
        print(json.dumps({"ok": False, "code": "crewai_unavailable"}))
        return 0
    try:
        agent = Agent(role=request.get("role", "assistant"), goal=request.get("goal", ""), backstory="", verbose=False)
        task = Task(description=request.get("task", ""), expected_output="text", agent=agent)
        crew = Crew(agents=[agent], tasks=[task])
        result = crew.kickoff()
        print(json.dumps({"ok": True, "code": "ok", "output": str(result)}))
        return 0
    except Exception as error:
        print(json.dumps({"ok": False, "code": "crewai_failed", "error": type(error).__name__}))
        return 0


if __name__ == "__main__":
    raise SystemExit(main())
