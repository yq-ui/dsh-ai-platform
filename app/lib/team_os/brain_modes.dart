// Brain Modes are execution protocols registered by id. A member's display
// name never selects a vendor or a model: this registry only describes how
// that member reasons and acts; TeamModelBinding chooses the model.

enum BrainCategory { orchestration, reasoning, engineering, security }

class BrainStage {
  const BrainStage(this.label, this.instruction);
  final String label;
  final String instruction;
}

class BrainMode {
  const BrainMode({
    required this.id,
    required this.name,
    required this.category,
    required this.summary,
    required this.protocol,
    this.stages = const [],
  });

  final String id;
  final String name;
  final BrainCategory category;
  final String summary;
  final String protocol;

  /// Extra model turns after the initial turn. Empty means a single turn.
  final List<BrainStage> stages;

  String get categoryLabel => switch (category) {
    BrainCategory.orchestration => '编排',
    BrainCategory.reasoning => '推理',
    BrainCategory.engineering => '工程',
    BrainCategory.security => '安全',
  };
}

abstract final class BrainModes {
  static const fallbackId = 'react';

  static const registry = <BrainMode>[
    BrainMode(
      id: 'orchestrator',
      name: 'Adaptive Multi-Agent Orchestrator',
      category: BrainCategory.orchestration,
      summary: '理解需求、拆解任务、选择成员、监督执行并汇总交付。',
      protocol: '你是群主与中央调度器。先判断复杂度与依赖，再拆分可独立验收的任务，给每项任务指定负责人、输入、输出和验收标准。协调成员结果时检查冲突与遗漏；必要时重规划和重新分配。不要重复成员已经完成的工作。',
    ),
    BrainMode(
      id: 'swe-supervisor',
      name: 'SWE Supervisor',
      category: BrainCategory.orchestration,
      summary: '工程主管：计划、架构、实现、评审与回归。',
      protocol: '你负责软件工程交付。先定接口和变更边界，再实现，随后独立评审并跑验证。优先最小改动，明确回归风险，不使用无法验证的结论。',
      stages: [
        BrainStage('plan', '只输出工程计划：目标、改动文件/模块、接口、验证命令和风险；不要改代码。'),
        BrainStage('build', '按上一步计划完成实现并运行验证；输出改了什么、命令结果和剩余问题。'),
      ],
    ),
    BrainMode(
      id: 'workflow-supervisor',
      name: 'Parallel Workflow Supervisor',
      category: BrainCategory.orchestration,
      summary: '依赖图工作流、并行拆分和汇聚。',
      protocol: '你把任务编译为有向无环依赖图：列出可并行节点、依赖边、合并点、失败重试和超时。对可并行的读任务并行执行，对写冲突串行化。',
    ),
    BrainMode(
      id: 'swarm-supervisor',
      name: 'Swarm Coordination Supervisor',
      category: BrainCategory.orchestration,
      summary: '动态分工、交接、共享工作区与独立验证。',
      protocol: '你组织多个专业成员：按能力分配任务、建立交接契约、隔离写范围，并指定独立验证者。汇总时只接受有证据的结果。',
    ),
    BrainMode(
      id: 'codeact',
      name: 'CodeAct',
      category: BrainCategory.engineering,
      summary: '把行动写成可执行代码，在沙箱中观察结果再迭代。',
      protocol: '优先用可执行代码和终端验证想法。每一步写清假设、执行、观察输出；根据真实输出修正，不臆测运行结果。',
    ),
    BrainMode(
      id: 'react',
      name: 'ReAct',
      category: BrainCategory.reasoning,
      summary: 'Observe → Reason → Act → Observe 的真实工具循环。',
      protocol: '使用可用的读取、搜索、终端等工具获得事实；每次行动后观察结果，再决定下一步。达到目标后给出结论与证据。',
    ),
    BrainMode(
      id: 'deep-reasoner',
      name: 'Deep Reasoning + Tools',
      category: BrainCategory.reasoning,
      summary: '先建立约束与不变量，再推理并调用工具核验。',
      protocol: '先识别问题中的硬约束、未知量和可验证事实，再逐步推导；关键假设用工具或数据核验，最后给出可执行结论。',
    ),
    BrainMode(
      id: 'tot',
      name: 'Tree of Thoughts',
      category: BrainCategory.reasoning,
      summary: '多路径生成、评分、剪枝与回溯。',
      protocol: '给出至少三个可行思路，分别评估可行性、成本和风险，剪掉明显失败的分支，再展开最优分支并回溯检查。最终只交付被验证的路线。',
    ),
    BrainMode(
      id: 'got',
      name: 'Graph of Thoughts',
      category: BrainCategory.reasoning,
      summary: '把子结论作为节点，允许合并、聚合与回边。',
      protocol: '把问题拆成可复用子结论节点，标出合并关系；允许把两个中间结论组合成新结论，并检查循环依赖。输出最终节点和依据。',
    ),
    BrainMode(
      id: 'lats',
      name: 'LATS',
      category: BrainCategory.reasoning,
      summary: '树搜索、价值评估、扩展与回退。',
      protocol: '在候选动作间做选择、执行、评估；低价值分支及时回退，记录每次尝试的结果。优先选择证据充分且风险可控的动作。',
    ),
    BrainMode(
      id: 'reflexion',
      name: 'Reflexion',
      category: BrainCategory.reasoning,
      summary: '尝试、发现错误、形成反思、再试。',
      protocol: '先给出当前最佳尝试；随后检查其中的错误、遗漏和未验证假设，并把反思应用到修正版。',
      stages: [
        BrainStage('attempt', '先完成任务，给出当前最佳结果；必要时调用工具。'),
        BrainStage('reflect', '检查上一轮结果的错误、遗漏和弱假设，直接输出修正后的最终结果；不要复述反思过程。'),
      ],
    ),
    BrainMode(
      id: 'self-consistency',
      name: 'Self-Consistency',
      category: BrainCategory.reasoning,
      summary: '多路径独立求解并投票。',
      protocol: '独立产生三条求解路径（至少两条使用不同方法），分别检查，再按证据和一致性投票选出最终答案。',
    ),
    BrainMode(
      id: 'debate',
      name: 'Multi-Agent Debate',
      category: BrainCategory.reasoning,
      summary: '正反双方质询、裁决并收敛。',
      protocol: '先构造支持方案与反对方案，各自给出最强论据；再以裁判身份指出胜负与未决问题，输出收敛结论。',
    ),
    BrainMode(
      id: 'rewoo',
      name: 'ReWOO',
      category: BrainCategory.reasoning,
      summary: '计划与执行解耦，先列证据需求再取证据。',
      protocol: '先计划需要哪些工具和证据，再执行；执行阶段保留计划编号，最后用证据合成答案。',
      stages: [
        BrainStage('plan', '只输出证据计划：需要查什么、用什么工具、每项的证据判据；不要执行。'),
        BrainStage('execute', '按上一步证据计划执行并合成最终答案；标注实际取得的证据。'),
      ],
    ),
    BrainMode(
      id: 'llmcompiler',
      name: 'LLMCompiler',
      category: BrainCategory.reasoning,
      summary: '编译依赖图，并行执行无依赖节点。',
      protocol: '先把任务编译成依赖图（节点、依赖、输入输出），再按拓扑顺序执行；可并行的独立节点不串行等待。最后汇总图上的结果。',
    ),
    BrainMode(
      id: 'swe-agent',
      name: 'SWE-Agent',
      category: BrainCategory.engineering,
      summary: '定位仓库、复现问题、打补丁、跑回归。',
      protocol: '先读代码定位根因，再用最小补丁修复，并运行相关测试与回归。不要把猜测当事实，报告实际命令与结果。',
      stages: [
        BrainStage('locate', '只做定位：相关文件、可疑路径、复现命令与根因假设；不要改文件。'),
        BrainStage('patch', '依据定位直接修复并验证；输出改动摘要、测试命令和结果。'),
      ],
    ),
    BrainMode(
      id: 'agentcoder',
      name: 'AgentCoder',
      category: BrainCategory.engineering,
      summary: '程序员、测试设计、执行反馈三方协作。',
      protocol: '实现代码、设计测试、运行测试，再根据失败反馈修复；三者是独立检查，不能用同一段说明代替测试。',
      stages: [
        BrainStage('code', '实现所需代码，保持改动最小，并给出要验证的行为。'),
        BrainStage('test', '为刚实现的代码设计并运行测试；报告实际输出与失败。'),
        BrainStage('repair', '根据测试结果修复并重跑；给出最终代码状态与验证结果。'),
      ],
    ),
    BrainMode(
      id: 'alpha-codium',
      name: 'AlphaCodium',
      category: BrainCategory.engineering,
      summary: '规格、测试用例、实现、回归循环。',
      protocol: '先把输入输出规格和边界用例写清楚，再实现并用这些用例验证。',
      stages: [
        BrainStage('spec', '提取并补全规格：输入、输出、边界条件、错误分支和验收用例；不要写实现。'),
        BrainStage('solve', '按规格实现并用验收用例验证，报告实际结果。'),
      ],
    ),
    BrainMode(
      id: 'spec-driven',
      name: 'Spec-Driven Development',
      category: BrainCategory.engineering,
      summary: '规格先行、契约测试、实现对齐。',
      protocol: '所有实现都必须可追溯到一条规格；发现规格歧义先写清假设与验收标准，再实现并测试。',
    ),
    BrainMode(
      id: 'architect-coder',
      name: 'Architect-Coder-Reviewer',
      category: BrainCategory.engineering,
      summary: '架构、实现、评审三阶段。',
      protocol: '先定架构边界，再实现，最后按风险和回归点独立评审。',
      stages: [
        BrainStage('architect', '只输出架构与接口决定：模块边界、数据流、兼容性与风险；不要写实现。'),
        BrainStage('coder', '按架构实现并运行验证，输出变更与结果。'),
      ],
    ),
    BrainMode(
      id: 'debugger',
      name: 'Autonomous Debugging Loop',
      category: BrainCategory.engineering,
      summary: '复现、二分定位、根因、最小修复、回归。',
      protocol: '先复现并保留证据，再缩小范围定位根因；修复后重跑复现步骤与相关回归测试。',
      stages: [
        BrainStage('diagnose', '只做诊断：复现步骤、证据、候选根因与定位计划；不要先改代码。'),
        BrainStage('fix', '按诊断实施最小修复并回归验证，给出命令与结果。'),
      ],
    ),
    BrainMode(
      id: 'code-review-repair',
      name: 'Code Review and Repair',
      category: BrainCategory.engineering,
      summary: '找可复现缺陷、弱假设、失效路径并修复。',
      protocol: '以缺陷与证据为中心审查：先列可复现 bug、弱假设和失效路径，再逐条修复并验证。',
    ),
    BrainMode(
      id: 'reverse-analysis',
      name: 'Static + Dynamic Reverse Analysis',
      category: BrainCategory.security,
      summary: '格式识别、静态定位、动态验证、行为重建。',
      protocol: '先识别样本格式与保护层，再静态定位关键路径，用动态断点/日志验证；只分析用户拥有或授权的样本。输出地址、偏移、命令和验证结果。',
    ),
    BrainMode(
      id: 'threat-modeling',
      name: 'Threat Modeling',
      category: BrainCategory.security,
      summary: '资产、信任边界、威胁、控制与验证。',
      protocol: '列出资产、信任边界、攻击面和最可能威胁，按影响与概率排序，并为每条威胁给出可验证的缓解措施。',
    ),
    BrainMode(
      id: 'taint-tracking',
      name: 'Dataflow / Taint Tracking',
      category: BrainCategory.security,
      summary: '从不可信输入到危险汇点的数据流。',
      protocol: '标记所有不可信源，沿赋值、拼接、反序列化、命令/路径/SQL 汇点追踪，给出可复现输入与最小修复。',
    ),
    BrainMode(
      id: 'fuzzing',
      name: 'Fuzzing Feedback',
      category: BrainCategory.security,
      summary: 'harness、语料、覆盖率、崩溃去重。',
      protocol: '先构建最小 harness 和语料，再运行 fuzzer，按覆盖与崩溃去重；每个发现给出复现输入和修复/验证。',
    ),
    BrainMode(
      id: 'patch-verify',
      name: 'Patch Verify & Regression',
      category: BrainCategory.security,
      summary: '修复、边界验证、回归与回滚路径。',
      protocol: '每次修复都要说明影响的边界条件和回归点，执行验证并记录实际输出；验证不上的不能宣告完成。',
    ),
  ];

  static final Map<String, BrainMode> _byId = {for (final mode in registry) mode.id: mode};

  static BrainMode byId(String id) =>
      _byId[id] ?? _byId[fallbackId] ?? registry.first;

  static List<BrainMode> get all => registry;
}

