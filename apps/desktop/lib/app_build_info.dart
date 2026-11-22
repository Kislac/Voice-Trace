const appVersion = String.fromEnvironment('APP_VERSION', defaultValue: '0.1.0');

const appBuild = String.fromEnvironment('APP_BUILD', defaultValue: 'local');

const appChannel = String.fromEnvironment(
  'APP_CHANNEL',
  defaultValue: 'development',
);

const appGitBranch = String.fromEnvironment(
  'APP_GIT_BRANCH',
  defaultValue: 'unknown',
);

const appGitCommit = String.fromEnvironment(
  'APP_GIT_COMMIT',
  defaultValue: 'unknown',
);
