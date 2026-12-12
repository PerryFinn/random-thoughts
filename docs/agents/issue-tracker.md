# Issue tracker：GitHub

本仓库的 issue 和 spec 存放在 GitHub Issues 中。所有操作使用 `gh` CLI。

`gh` 会根据 Git remote 选择仓库。每次会话首次创建 issue 前，运行 `gh repo view --json nameWithOwner`。目标应为 `PerryFinn/random-thoughts`。如果不符，先向用户确认，避免把 issue 发到上游仓库或技能来源仓库。

## 约定

- **创建 issue** 使用 `gh issue create --title "..." --body "..."`。多行正文可用 heredoc 配合 `--body-file -`。
- **读取 issue** 使用 `gh issue view <number> --json number,title,body,labels,comments`，同时获取正文、标签和评论。
- **列出 issue** 使用 `gh issue list --state open --json number,title,body,labels,comments --jq '[.[] | {number, title, body, labels: [.labels[].name], comments: [.comments[].body]}]'`，按需调整 `--state` 或添加 `--label`。
- **关联子 issue** 创建时使用 `gh issue create --parent <parent> ...`，已有 issue 使用 `gh issue edit <parent> --add-sub-issue <child>`。
- **添加阻塞关系** 优先使用 GitHub 原生依赖。创建时使用 `gh issue create --blocked-by <n>,<n> ...`，已有 issue 使用 `gh issue edit <child> --add-blocked-by <blocker>`。
- **统计未关闭的阻塞项** 使用 `gh api repos/{owner}/{repo}/issues/<n> --jq .issue_dependencies_summary.blocked_by`。也可用 `gh issue view <n> --json blockedBy --jq '[.blockedBy.nodes[] | select(.state == "OPEN")] | length'`。所有阻塞项关闭后，ticket 才算解除阻塞。
- **评论 issue** 使用 `gh issue comment <number> --body "..."`。
- **添加或移除标签** 使用 `gh issue edit <number> --add-label "..."` 或 `--remove-label "..."`。
- **关闭 issue** 先用 `gh issue comment <number> --body "..."` 说明原因，再执行 `gh issue close <number>`。这样即使 issue 已关闭，也能保留说明。

技能要求“发布到 issue tracker”时，创建 GitHub issue。要求“获取相关 ticket”时，按上面的读取命令获取 issue。

### 兼容旧版 gh

如果 `gh` 不支持上述子 issue 或阻塞参数，可先用 `gh api repos/{owner}/{repo}/issues/<n> --jq .id` 获取子 issue 或阻塞项的数据库 ID。以下命令需要该 ID，不能用 issue 编号或 `node_id`。

- 关联子 issue 使用 `gh api --method POST repos/{owner}/{repo}/issues/<parent>/sub_issues -F sub_issue_id=<child-db-id>`。
- 添加阻塞关系使用 `gh api --method POST repos/{owner}/{repo}/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`。

如果仓库不支持对应功能，在子 issue 正文开头用 `Part of #<parent>` 标记父级，用 `Blocked by: #<n>, #<n>` 记录阻塞项。

## 将 Pull Request 作为 triage 请求入口

**PRs as a request surface: no.**

启用后，PR 使用与 issue 相同的标签和状态。

- **读取 PR** 先用 `gh pr view <number>` 读取正文，再用 `gh pr view <number> --comments` 读取评论，用 `gh pr diff <number>` 查看改动。
- **列出用于 triage 的外部 PR** 使用 `gh api --paginate 'repos/{owner}/{repo}/pulls?state=open' --jq '.[] | select(.author_association | IN("OWNER","MEMBER","COLLABORATOR") | not) | {number, title, author: .user.login, author_association, labels: [.labels[].name]}'`。
- **评论、添加或移除标签、关闭** 分别使用 `gh pr comment`、`gh pr edit --add-label` 或 `--remove-label`、`gh pr close`。

GitHub 的 issue 和 PR 共用编号。单独出现的 `#42` 可能指 issue 或 PR。先运行 `gh pr view 42`，失败后再运行 `gh issue view 42`。

## Wayfinding 操作

供 `/wayfinder` 使用。地图是一个 GitHub issue，每张 ticket 是它的子 issue。

- **地图** 使用 `gh issue create --label wayfinder:map` 创建，正文包含 Notes、Decisions-so-far 和 Fog。
- **子 ticket** 按上面的约定关联到地图，添加 `wayfinder:<type>` 标签，类型为 `research`、`prototype`、`grilling` 或 `task`。如果不支持子 issue，还需将子任务添加到地图正文的任务列表。
- **前沿查询** 按地图顺序选取第一个未关闭、无人认领且没有未关闭阻塞项的子 issue。使用 `gh api --paginate repos/{owner}/{repo}/issues/<map>/sub_issues --jq '.[] | select(.state == "open" and (.assignees | length) == 0 and .issue_dependencies_summary.blocked_by == 0) | "#\(.number) \(.title)"'`。如果不支持子 issue，从地图的任务列表读取。使用正文记录依赖时，逐项检查 `Blocked by` 中的 issue 是否已关闭。
- **认领** 使用 `gh issue edit <n> --add-assignee @me` 将 ticket 分配给自己。这是认领会话中的第一次写操作。
- **解决** 先执行 `gh issue comment <n> --body "<answer>"`，再执行 `gh issue close <n>`，最后将摘要和链接追加到地图的 Decisions-so-far。
