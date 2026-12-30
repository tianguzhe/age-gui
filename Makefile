# 构建逻辑在 Scripts/build.sh，版本号只在 project.yml 里改。
LSREGISTER := /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
.DEFAULT_GOAL := help
.PHONY: help lint test package clean unregister-apps

help: ## 列出可用命令
	@awk -F ':.*## ' '/^[a-z-]+:.*## / { printf "make %-10s %s\n", $$1, $$2 }' $(firstword $(MAKEFILE_LIST))

lint: ## 检查格式，不改文件
	swiftformat --lint .

test: ## 运行测试
	bash Scripts/build.sh --test-only

package: ## 打包到 dist/
	bash Scripts/build.sh --skip-tests

clean: unregister-apps ## 删除构建产物
	rm -rf .build dist

# macOS registers every App it sees, even in hidden folders, and then shows duplicates.
# Output is hidden because lsregister reports an error for Apps that were never registered.
unregister-apps:
	@if [ -x "$(LSREGISTER)" ] && [ -d .build ]; then \
		find "$(CURDIR)/.build" -type d -name '*.app' -prune -exec "$(LSREGISTER)" -u {} \; >/dev/null 2>&1; \
	fi
