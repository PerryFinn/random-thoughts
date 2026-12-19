# 仓库指南

按当前任务读取并遵循对应文档。

- 新增功能、调整后台任务或窗口生命周期、排查性能问题时，先读[架构与性能](docs/architecture.md)。
- 修改项目结构、Swift 代码、界面交互或资源时，先读[开发指南](docs/development.md)。
- 构建、编写测试、验证改动或测量性能时，先读[构建与测试](docs/testing.md)。默认只构建或运行隔离测试。
- 仅在用户明确要求时，按[启动与调试](docs/testing.md#启动与调试)启动应用、运行生产宿主测试或 UI 测试。
- 准备提交或拉取请求时，遵循[提交与拉取请求指南](docs/development.md#提交与拉取请求)。

## Agent skills

### Issue tracker

Issue 和 spec 存放在 GitHub Issues。按[操作指南](docs/agents/issue-tracker.md)使用 `gh`。

### Triage labels

分类 Issue 或更新标签时，按[标签映射](docs/agents/triage-labels.md)使用 5 个默认 triage 标签。

### Domain docs

本仓库采用单上下文。探索代码或核对业务术语时，按[领域文档指南](docs/agents/domain.md)读取[术语表](GLOSSARY.md)和相关架构决策。
