local json = require("@std/json")
local path = require("@std/path")

local github = require("@root/github")
local paths = require("@root/paths")
local types = require("@root/types")

export type Entry = {
	worktree: types.Worktree,
	pullRequest: types.PullRequest?,
}

-- Everything Hop knows about local work at one moment: every worktree with its
-- associated PR, plus open PRs that have no local worktree yet.
export type Snapshot = {
	generatedAt: number,
	entries: { Entry },
	pullRequests: { types.PullRequest },
}

local function build(worktrees: { types.Worktree }, pullRequests: { types.PullRequest }, generatedAt: number): Snapshot
	local index = github.indexPullRequests(pullRequests)
	local used: { [string]: boolean } = {}
	local entries: { Entry } = {}
	for _, worktree in worktrees do
		local pullRequest: types.PullRequest? = nil
		if worktree.repository and worktree.branch then
			local key = github.pullRequestKey(worktree.repository, worktree.branch)
			pullRequest = index[key]
			used[key] = true
		end
		table.insert(entries, { worktree = worktree, pullRequest = pullRequest })
	end

	local unmatched: { types.PullRequest } = {}
	for key, pullRequest in index do
		if not used[key] and pullRequest.state == "OPEN" then
			table.insert(unmatched, pullRequest)
		end
	end
	table.sort(unmatched, function(left: types.PullRequest, right: types.PullRequest)
		if left.repository == right.repository then
			return left.number > right.number
		end
		return left.repository < right.repository
	end)
	return {
		generatedAt = generatedAt,
		entries = entries,
		pullRequests = unmatched,
	}
end

local function repositoryName(worktree: types.Worktree): string
	if worktree.repository then
		return worktree.repository:match("/(.+)$") or worktree.repository
	end
	local root = worktree.root or tostring(worktree.path)
	return paths.basename(root)
end

-- Repositories without an `origin/HEAD` fall back to the conventional default branch names.
local function isDefaultBranch(worktree: types.Worktree): boolean
	if worktree.branch == nil then
		return false
	elseif worktree.defaultBranch then
		return worktree.branch == worktree.defaultBranch
	end
	return worktree.branch == "main" or worktree.branch == "master"
end

-- `activity` adds each worktree's last use, which changes too often to cache.
local function entriesToJson(entries: { Entry }, activity: ((worktree: types.Worktree) -> number)?): json.Array
	local worktrees: json.Array = {}
	for _, entry in entries do
		local worktree = entry.worktree
		local repository: json.Object = {
			name = repositoryName(worktree),
			root = worktree.root,
			remote = worktree.repository,
			defaultBranch = worktree.defaultBranch,
		}
		local pr: json.Object? = nil
		if entry.pullRequest then
			pr = {
				repository = entry.pullRequest.repository,
				number = entry.pullRequest.number,
				title = entry.pullRequest.title,
				url = entry.pullRequest.url,
				branch = entry.pullRequest.branch,
				state = entry.pullRequest.state,
				draft = entry.pullRequest.draft,
				author = entry.pullRequest.author,
			}
		end
		local item: json.Object = {
			repository = repository,
			path = tostring(worktree.path),
			branch = worktree.branch,
			head = worktree.head,
			primary = worktree.primary,
			onDefaultBranch = isDefaultBranch(worktree),
			lastActivity = if activity then activity(worktree) else nil,
			pr = pr,
		}
		table.insert(worktrees, item)
	end
	return worktrees
end

local function toJson(snapshot: Snapshot, activity: ((worktree: types.Worktree) -> number)?): json.Object
	local pullRequests: json.Array = {}
	for _, pullRequest in snapshot.pullRequests do
		local pullRequestItem: json.Object = {
			repository = pullRequest.repository,
			number = pullRequest.number,
			title = pullRequest.title,
			url = pullRequest.url,
			branch = pullRequest.branch,
			state = pullRequest.state,
			draft = pullRequest.draft,
			author = pullRequest.author,
		}
		table.insert(pullRequests, pullRequestItem)
	end
	return {
		generatedAt = snapshot.generatedAt,
		worktrees = entriesToJson(snapshot.entries, activity),
		pullRequests = pullRequests,
	}
end

local function optionalString(value: json.Value): string?
	return if type(value) == "string" then value else nil
end

local function pullRequestFromJson(value: json.Value): types.PullRequest?
	local object = json.asObject(value)
	if object == nil then
		return nil
	end
	local number = object.number
	local url = object.url
	local branch = object.branch
	local repository = object.repository
	if
		type(number) ~= "number"
		or type(url) ~= "string"
		or type(branch) ~= "string"
		or type(repository) ~= "string"
	then
		return nil
	end
	local draft = object.draft
	return {
		number = number,
		url = url,
		branch = branch,
		repository = repository,
		title = optionalString(object.title),
		state = optionalString(object.state),
		draft = if type(draft) == "boolean" then draft else nil,
		author = optionalString(object.author),
	}
end

-- Returns nil unless every item is a worktree this version of Hop wrote.
local function entriesFromJson(value: json.Value): { Entry }?
	local worktrees = json.asArray(value)
	if worktrees == nil then
		return nil
	end
	local entries: { Entry } = {}
	for _, item in worktrees do
		local worktreeObject = json.asObject(item)
		local worktreePath = if worktreeObject then worktreeObject.path else nil
		if worktreeObject == nil or type(worktreePath) ~= "string" then
			return nil
		end
		local repository: json.Object = json.asObject(worktreeObject.repository) or {}
		table.insert(entries, {
			worktree = {
				path = path.parse(worktreePath),
				branch = optionalString(worktreeObject.branch),
				repository = optionalString(repository.remote),
				root = optionalString(repository.root),
				head = optionalString(worktreeObject.head),
				defaultBranch = optionalString(repository.defaultBranch),
				primary = worktreeObject.primary == true,
			},
			pullRequest = pullRequestFromJson(worktreeObject.pr),
		})
	end
	return entries
end

-- Returns nil for anything that is not a snapshot this version of Hop wrote.
local function fromJson(value: json.Value): Snapshot?
	local object = json.asObject(value)
	if object == nil then
		return nil
	end
	local generatedAt = object.generatedAt
	local entries = entriesFromJson(object.worktrees)
	local pullRequests = json.asArray(object.pullRequests)
	if type(generatedAt) ~= "number" or entries == nil or pullRequests == nil then
		return nil
	end

	local unmatched: { types.PullRequest } = {}
	for _, item in pullRequests do
		local pullRequest = pullRequestFromJson(item)
		if pullRequest then
			table.insert(unmatched, pullRequest)
		end
	end
	return {
		generatedAt = generatedAt,
		entries = entries,
		pullRequests = unmatched,
	}
end

return table.freeze({
	build = build,
	entriesFromJson = entriesFromJson,
	entriesToJson = entriesToJson,
	fromJson = fromJson,
	isDefaultBranch = isDefaultBranch,
	repositoryName = repositoryName,
	toJson = toJson,
})
