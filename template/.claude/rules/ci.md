# CI

- **CI-1** Put each CI job in one of four groups, run one after the other: setup jobs need nothing, checks need every setup job, deploys need every check, and cleanup jobs need every setup, check and deploy job.
