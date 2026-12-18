# 交接：把 Relocate 的源发布切到共享构建器

## 背景

`jzksnsjswkw/repo` 的 `gh-pages` 分支同时服务 Relocate 和 Pusher，两个项目各自
的 workflow 都用 `keep_files: false` 整目录替换。

因此**每个项目都必须知道「别人在这个源里有什么」**，否则一次发布就把另一个项目
从源里删掉。2026-11-26 就发生过一次：Pusher 重跑索引，Relocate 的四条条目全部
消失。

现在这份「索引构建 + 向前继承」的逻辑**收拢成一份**，放在：

```
jzksnsjswkw/repo  →  tools 分支
  tools/
    make_index.py        唯一一份构建器
    index.html           落地页模板
    CydiaIcon*.png       源图标
    pusher.png           Pusher 包图标
    relocate.png         Relocate 包图标
    depiction/
      pusher.json
      relocate.json
      shots/             截图（两个项目共用目录）
    README.md
```

两个项目都调用它，谁发版谁负责带上别人的条目。

---

## 需要改的三个地方

### 一、删除仓库里自带的构建资产

```bash
git rm .github/scripts/make_index.py \
       .github/scripts/index.html \
       .github/scripts/CydiaIcon.png \
       .github/scripts/CydiaIcon@2x.png \
       .github/scripts/CydiaIcon@3x.png \
       .github/scripts/relocate.png \
       .github/scripts/icon.png
git rm -r .github/scripts/depiction
```

这些文件已经在 `tools` 分支里了。留两份的唯一后果是某天只改了一边。

> `icon.png` 是 Relocate 早期用的占位图，现在不再被任何包引用 ——
> 新版构建器从每个 deb 自己的 `Icon:` 字段读文件名。

### 二、workflow 加一步「拉取共享构建器」

在 `Fetch the release's debs` 之后、`Build the index` 之前插入：

```yaml
      - name: Fetch the shared index builder
        # One implementation for every project that publishes into this source.
        # Each project used to carry its own copy; two copies of the carry-forward
        # rule means the one nobody edited that day deletes the other project's
        # rows, which is how Relocate disappeared from the source on 2026-11-26.
        run: |
          mkdir -p tools
          curl -fsSL --retry 3 --max-time 60 \
            "https://github.com/jzksnsjswkw/repo/archive/refs/heads/tools.tar.gz" \
            -o tools.tar.gz
          tar -xzf tools.tar.gz --strip-components=2 -C tools repo-tools/tools
          ls -la tools
```

用 tarball 而不是 checkout / submodule：两个仓库相互独立，不想为了一个脚本
引入额外的仓库依赖。

### 三、替换 `Build the index` 一步

```yaml
      - name: Build the index
        run: |
          # dpkg-deb reads the control fields, and macOS has no dpkg.
          brew install dpkg zstd
          # A venv rather than --break-system-packages: Homebrew's Python is
          # externally managed (PEP 668) and installing into it can break brew.
          python3 -m venv .venv
          .venv/bin/pip install --quiet python-debian

          .venv/bin/python tools/make_index.py \
            --project relocate \
            --tag "${{ steps.tag.outputs.value }}" \
            --out repo \
            --previous /tmp/previous-Packages \
            --debs staged/*.deb
          ls -la repo/debs 2>/dev/null || true
```

**唯一的实质变化是 `--project relocate`。** 其余参数和原来一样。

`Fetch the current index` 那一步不用动。

---

## 验证

改完先手动跑一次 `workflow_dispatch`，然后检查：

```bash
curl -s "https://jzksnsjswkw.github.io/repo/Packages?x=$RANDOM" \
  | grep -E "^Package:|^Name:|^Architecture:" | paste - - -
```

应该看到 **6 条**：

```
com.jzksnsjswkw.relocate-rootless   Relocate-rootless   iphoneos-arm64
com.jzksnsjswkw.relocate-rootless   Relocate-rootless   iphoneos-arm64e
com.jzksnsjswkw.pusher-rootless     Pusher-rootless     iphoneos-arm64
com.jzksnsjswkw.pusher-rootless     Pusher-rootless     iphoneos-arm64e
com.82flex.libsandyxpc              libSandyXpc         iphoneos-arm64
com.82flex.libsandyxpc              libSandyXpc         iphoneos-arm64e
```

再看图标和落地页：

```bash
curl -sI "https://jzksnsjswkw.github.io/repo/relocate.png" | head -1   # 200
curl -sI "https://jzksnsjswkw.github.io/repo/pusher.png"   | head -1   # 200
curl -s  "https://jzksnsjswkw.github.io/repo/index.html" | grep -c 'class="name"'  # 3
```

---

## 共享构建器的行为

### 向前继承

```
输入：本次 release 的 deb + 线上 Packages
输出：本次的条目 + 线上所有未冲突的条目
```

去重键是 **`(Package, Architecture)`**，不是包名。

这点很重要：一次只发布一个架构时，另一个架构的条目会继续继承。如果按包名去重，
只发 arm64e 就会让 arm64 从源里消失。

### `obsolete` 按项目隔离

```python
PROJECTS = {
    "pusher":   {"obsolete": {"com.jzksnsjswkw.pusher",
                              "com.jzksnsjswkw.pusher-roothide"}},
    "relocate": {"obsolete": {"com.jzksnsjswkw.relocate",
                              "com.jzksnsjswkw.relocate-roothide"}},
}
```

Relocate 调 `--project relocate` 时只会清理自己的历史包名，
`com.jzksnsjswkw.pusher-*` 不受影响，反之亦然。

### 图标从 deb 自己的 `Icon:` 字段读

不再有 `PROJECT_ICONS` 映射表。每个包的 `Icon:` 写了什么，就复制哪个文件到
发布目录。因此：

- 换图标名不用改脚本，改 `control` 即可
- 两个项目不会因为共用文件名而互相覆盖
- 继承来的条目也会带上它自己的图标

---

## 加新项目

在 `tools/make_index.py` 的 `PROJECTS` 里加一项：

```python
"新项目": {
    "releases": "https://github.com/jzksnsjswkw/<repo>/releases/download",
    "icons": {},          # 一般留空，从 deb 读
    "obsolete": {"com.jzksnsjswkw.<旧包名>"},
    "depiction": {"com.jzksnsjswkw.<新包名>": "<页面>.json"},
},
```

图标放进 `tools/`，depiction JSON 放进 `tools/depiction/`，然后 workflow 里
`--project 新项目`。

别的地方都不用动。

---

## 如果不想改

也可以继续用 Relocate 仓库里那份 `make_index.py`。但要知道：

**它和 `tools` 分支那份是两份独立实现**，行为已经开始分叉：

| | Relocate 旧脚本 | tools 分支 |
|---|---|---|
| 图标来源 | 硬编码 `PROJECT_ICONS` 表 | 读 deb 的 `Icon:` 字段 |
| 继承条目的图标 | 按表重写 | 沿用原值 |
| `obsolete` | 全局一份 | 按项目隔离 |
| 去重键 | `(Package, Architecture)` | 同 |
| 落地页 | 生成 | 生成 |

改一边不会影响另一边。哪天真出了问题，得两个地方都查。

---

## 参考

Pusher 那边的改动可以直接对照：

- 提交 `411d4f8` —— 删掉自带资产，改成拉取 `tools`
- `.github/workflows/repo.yml` —— 完整的 workflow 写法

共享构建器的完整实现：

```
https://github.com/jzksnsjswkw/repo/blob/tools/tools/make_index.py
```
