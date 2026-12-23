local path = require("@std/path")
local test = require("@std/test")

local github = require("@root/github")
local types = require("@root/types")

local function pullRequestJson(number: number, branch: string, extra: string?): string
	return `\{"number":{number},"title":"PR {number}","headRefName":"{branch}","url":"https://github.com/example/widgets/pull/{number}","state":"OPEN","isDraft":true{extra or ""}}`
end

local function hasArgument(argv: { string }, value: string): boolean
	return table.find(argv, value) ~= nil
end

local function isAuthoredQuery(argv: { string }): boolean
	return argv[5]:find("viewer", 1, true) ~= nil
end

test.case("GitHub looks up pull requests by each worktree branch", function(assert)
	local branchQuery: { string } = {}
	local pullRequests = github.listPullRequests({
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/widgets",
			primary = false,
		},
	}, function(argv)
		if isAuthoredQuery(argv) then
			return {
				ok = true,
				exitCode = 0,
				stdout = '{"data":{"viewer":{"pullRequests":{"nodes":[]}}}}',
				stderr = "",
			}
		end
		branchQuery = argv
		return {
			ok = true,
			exitCode = 0,
			stdout = `\{"data":\{"branch1":\{"defaultBranchRef":\{"name":"main"},"pullRequests":\{"nodes":[{pullRequestJson(
				42,
				"feature/hop"
			)}]}}}}`,
			stderr = "",
		}
	end)
	assert.eq(branchQuery[1], "gh")
	assert.eq(branchQuery[3], "graphql")
	assert.eq(hasArgument(branchQuery, "owner1=example"), true)
	assert.eq(hasArgument(branchQuery, "name1=widgets"), true)
	assert.eq(hasArgument(branchQuery, "branch1=feature/hop"), true)
	assert.eq(#pullRequests, 1)
	assert.eq(pullRequests[1].number, 42)
	assert.eq(pullRequests[1].state, "OPEN")
	assert.eq(pullRequests[1].draft, true)
	assert.eq(pullRequests[1].repository, "example/widgets")
end)

test.case("GitHub skips default branches and fork pull requests", function(assert)
	local pullRequests = github.listPullRequests({
		{
			path = path.parse("/src/main"),
			branch = "main",
			repository = "example/widgets",
			primary = false,
		},
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/widgets",
			primary = false,
		},
	}, function(argv)
		if isAuthoredQuery(argv) then
			return {
				ok = true,
				exitCode = 0,
				stdout = '{"data":{"viewer":{"pullRequests":{"nodes":[]}}}}',
				stderr = "",
			}
		end
		return {
			ok = true,
			exitCode = 0,
			stdout = `\{"data":\{"branch1":\{"defaultBranchRef":\{"name":"main"},"pullRequests":\{"nodes":[{pullRequestJson(
				1,
				"main"
			)}]}},`
				.. `"branch2":\{"defaultBranchRef":\{"name":"main"},"pullRequests":\{"nodes":[{pullRequestJson(
					2,
					"feature/hop",
					',"isCrossRepository":true'
				)}]}}}}`,
			stderr = "",
		}
	end)
	assert.eq(#pullRequests, 0)
end)

test.case("GitHub includes the viewer's open pull requests only for known repositories", function(assert)
	local pages = 0
	local pullRequests = github.listPullRequests({
		{
			path = path.parse("/src/detached"),
			branch = nil,
			repository = "example/widgets",
			primary = false,
		},
	}, function(argv)
		pages += 1
		if pages == 1 then
			return {
				ok = true,
				exitCode = 0,
				stdout = `\{"data":\{"viewer":\{"pullRequests":\{"pageInfo":\{"hasNextPage":true,"endCursor":"next"},"nodes":[`
					.. `{pullRequestJson(7, "idea", ',"repository":{"nameWithOwner":"example/widgets"}')},`
					.. `{pullRequestJson(8, "other", ',"repository":{"nameWithOwner":"example/unknown"}')}]}}}}`,
				stderr = "",
			}
		end
		assert.eq(hasArgument(argv, "cursor=next"), true)
		return {
			ok = true,
			exitCode = 0,
			stdout = `\{"data":\{"viewer":\{"pullRequests":\{"pageInfo":\{"hasNextPage":false},"nodes":[{pullRequestJson(
				9,
				"later",
				',"repository":{"nameWithOwner":"example/widgets"}'
			)}]}}}}`,
			stderr = "",
		}
	end)
	assert.eq(pages, 2)
	assert.eq(#pullRequests, 2)
	assert.eq(pullRequests[1].number, 7)
	assert.eq(pullRequests[2].number, 9)
end)

test.case("GitHub matches the viewer's pull requests to remotes regardless of case", function(assert)
	local pullRequests = github.listPullRequests({
		{
			path = path.parse("/src/detached"),
			branch = nil,
			repository = "example/widgets",
			primary = false,
		},
	}, function()
		return {
			ok = true,
			exitCode = 0,
			stdout = `\{"data":\{"viewer":\{"pullRequests":\{"nodes":[{pullRequestJson(
				7,
				"idea",
				',"repository":{"nameWithOwner":"Example/Widgets"}'
			)}]}}}}`,
			stderr = "",
		}
	end)
	assert.eq(#pullRequests, 1)
	assert.eq(pullRequests[1].repository, "example/widgets")
end)

test.case("GitHub batches branch lookups into shared requests", function(assert)
	local worktrees: { types.Worktree } = {}
	for index = 1, 60 do
		table.insert(worktrees, {
			path = path.parse(`/src/branch-{index}`),
			branch = `branch-{index}`,
			repository = "example/widgets",
			primary = false,
		})
	end
	local branchCalls = 0
	github.listPullRequests(worktrees, function(argv)
		if not isAuthoredQuery(argv) then
			branchCalls += 1
		end
		return {
			ok = true,
			exitCode = 0,
			stdout = '{"data":{}}',
			stderr = "",
		}
	end)
	assert.eq(branchCalls, 3)
end)

test.case("GitHub finds an open pull request older than the latest closed ones", function(assert)
	local pullRequests, complete = github.listPullRequests({
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/widgets",
			primary = false,
		},
	}, function(argv)
		if isAuthoredQuery(argv) then
			return {
				ok = true,
				exitCode = 0,
				stdout = '{"data":{"viewer":{"pullRequests":{"nodes":[]}}}}',
				stderr = "",
			}
		end
		assert.eq(argv[5]:find("states: OPEN", 1, true) ~= nil, true)
		return {
			ok = true,
			exitCode = 0,
			stdout = `\{"data":\{"branch1":\{"openPullRequests":\{"nodes":[{pullRequestJson(3, "feature/hop")}]},`
				.. `"pullRequests":\{"nodes":[]}}}}`,
			stderr = "",
		}
	end)
	assert.eq(complete, true)
	assert.eq(#pullRequests, 1)
	assert.eq(pullRequests[1].number, 3)
end)

test.case("GitHub reports an incomplete lookup when a resolved repository omits a connection", function(assert)
	local pullRequests, complete = github.listPullRequests({
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/widgets",
			primary = false,
		},
	}, function(argv)
		if isAuthoredQuery(argv) then
			return {
				ok = true,
				exitCode = 0,
				stdout = '{"data":{"viewer":{"pullRequests":{"nodes":[]}}}}',
				stderr = "",
			}
		end
		return {
			ok = false,
			exitCode = 1,
			stdout = `\{"data":\{"branch1":\{"openPullRequests":null,"pullRequests":\{"nodes":[{pullRequestJson(
				2,
				"feature/hop"
			)}]}}}}`,
			stderr = "Something went wrong",
		}
	end)
	assert.eq(#pullRequests, 1)
	assert.eq(complete, false)
end)

test.case("GitHub reports an incomplete lookup when a query returns no data", function(assert)
	local pullRequests, complete = github.listPullRequests({
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/widgets",
			primary = false,
		},
	}, function()
		return {
			ok = false,
			exitCode = 1,
			stdout = "",
			stderr = "not authenticated",
		}
	end)
	assert.eq(#pullRequests, 0)
	assert.eq(complete, false)
end)

test.case("GitHub keeps branches that resolved when others in the batch fail", function(assert)
	local pullRequests, complete = github.listPullRequests({
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/widgets",
			primary = false,
		},
		{
			path = path.parse("/src/feature/hop"),
			branch = "feature/hop",
			repository = "example/missing",
			primary = false,
		},
	}, function(argv)
		if isAuthoredQuery(argv) then
			return {
				ok = false,
				exitCode = 1,
				stdout = "",
				stderr = "rate limited",
			}
		end
		return {
			ok = false,
			exitCode = 1,
			stdout = `\{"data":\{"branch1":\{"pullRequests":\{"nodes":[{pullRequestJson(42, "feature/hop")}]}},"branch2":null},"errors":[]}`,
			stderr = "Could not resolve to a Repository",
		}
	end)
	assert.eq(#pullRequests, 1)
	assert.eq(pullRequests[1].repository, "example/widgets")
	assert.eq(complete, false)
end)

test.case("GitHub reports an incomplete lookup when a repository resolves to null without explanation", function(assert)
	local _, complete = github.listPullRequests({ worktree("example/widgets", "feature/hop") }, function(argv)
		if isAuthoredQuery(argv) then
			return result(true, '{"data":{"viewer":{"pullRequests":{"nodes":[]}}}}', "")
		end
		return result(false, '{"data":{"branch1":null}}', "Something went wrong")
	end)
	assert.eq(complete, false)
end)

test.case("GitHub treats a repository it cannot find as a complete lookup", function(assert)
	local pullRequests, complete = github.listPullRequests({
		worktree("example/widgets", "feature/hop"),
		worktree("example/missing", "feature/hop"),
	}, function(argv)
		if isAuthoredQuery(argv) then
			return result(true, '{"data":{"viewer":{"pullRequests":{"nodes":[]}}}}', "")
		end
		return result(
			false,
			`\{"data":\{"branch1":\{"openPullRequests":\{"nodes":[]},"pullRequests":\{"nodes":[{pullRequestJson(
				42,
				"feature/hop"
			)}]}},"branch2":null},`
				.. `"errors":[\{"type":"NOT_FOUND","path":["branch2"],"message":"Could not resolve to a Repository"}]}`,
			"Could not resolve to a Repository"
		)
	end)
	assert.eq(#pullRequests, 1)
	assert.eq(complete, true)
end)

test.case("GitHub skips gh entirely without GitHub repositories", function(assert)
	local calls = 0
	local pullRequests = github.listPullRequests({
		{
			path = path.parse("/src/main"),
			branch = "main",
			repository = nil,
			primary = false,
		},
	}, function()
		calls += 1
		return {
			ok = false,
			exitCode = 1,
			stdout = "",
			stderr = "not authenticated",
		}
	end)
	assert.eq(calls, 0)
	assert.eq(#pullRequests, 0)
end)

test.case("GitHub indexes by branch and prefers open, then newest, pull requests", function(assert)
	local index = github.indexPullRequests({
		{
			number = 10,
			url = "https://github.com/example/widgets/pull/10",
			branch = "feature/hop",
			repository = "example/widgets",
			state = "MERGED",
		},
		{
			number = 12,
			url = "https://github.com/example/widgets/pull/12",
			branch = "feature/hop",
			repository = "example/widgets",
			state = "OPEN",
		},
		{
			number = 15,
			url = "https://github.com/example/widgets/pull/15",
			branch = "feature/hop",
			repository = "example/widgets",
			state = "CLOSED",
		},
	})
	local selected = index[github.pullRequestKey("example/widgets", "feature/hop")] or error("expected pull request")
	assert.eq(selected.number, 12)

	local closed = github.indexPullRequests({
		{
			number = 3,
			url = "https://github.com/example/widgets/pull/3",
			branch = "feature/hop",
			repository = "example/widgets",
			state = "CLOSED",
		},
		{
			number = 7,
			url = "https://github.com/example/widgets/pull/7",
			branch = "feature/hop",
			repository = "example/widgets",
			state = "CLOSED",
		},
	})
	local newest = closed[github.pullRequestKey("example/widgets", "feature/hop")] or error("expected pull request")
	assert.eq(newest.number, 7)
end)
