# Contextcrew

Contextcrew helps people continue any task when switching between coding agent clients or accounts.

## Language

**Project**:
A body of work with a shared goal and its own memory across clients, agents and accounts.
_Avoid_: Session, folder

**Workspace**:
A local directory associated with a project. A task can also take place entirely in chat.
_Avoid_: Project, session

**Personal preferences**:
The user’s default working conventions across projects, agents and accounts. A project can override them within its own scope.
_Avoid_: Project instructions

**Task**:
The user’s goal and the work toward it, which can span several sessions.
_Avoid_: Session, chat

**Project memory**:
Decisions, conventions and constraints that apply across a project’s tasks, agents, clients and accounts.
_Avoid_: Shared chat history

**Task memory**:
The requests, progress, evidence and open questions specific to one task across its sessions.
_Avoid_: Project history

**Session**:
A conversation with an AI agent in a particular client.
_Avoid_: Task, handoff

**Native resume**:
Reopening the same conversation in the client that owns the session, with its existing history.

**Handoff**:
A record of a task’s goal, progress, verification results, and remaining work that another session can use to continue.
_Avoid_: Session, transcript

**Checkpoint**:
The last recorded state of one task at a particular moment, including any action whose outcome is still unknown.
_Avoid_: Backup, restore point

**Task branch**:
A separate line of work that starts from an earlier checkpoint and has its own subsequent history.
_Avoid_: Git branch

**Turn**:
A user request and the agent’s work in response, which may end before the agent finishes.
_Avoid_: Session

**Agent**:
The AI assistant performing the work.
_Avoid_: Client, account

**Client**:
The interface through which a user works with an agent, such as a desktop app, IDE extension, or CLI. A client can support several providers.
_Avoid_: Agent, provider

**Provider**:
The service or organization supplying model access for a client.
_Avoid_: Client, account

**Account**:
The identity a user uses to access a provider’s service. Two sessions with the same agent can use different accounts.
_Avoid_: Session, subscription

**Account profile**:
A name the user gives an account to recognize it when choosing where to continue a task.
_Avoid_: Credentials
