# When a shipped change needs a postmortem and monitoring

Three triggers, for a project built with ckstack:

- it gets real users: anyone other than the people building it;
- a shipped defect reaches them;
- a release is rolled back by hand.

When one holds, write a postmortem and ask the owner to decide what will be monitored. ckstack provides no monitoring.

The postmortem is a blameless document in the store giving what happened, the impact, a timeline, the root cause and
the actions. Each action is also a node labelled `backlog`.
