# Contributing to Just Arduino Link

Thank you for your interest in contributing to **Just Arduino Link**. We welcome all contributions, including bug fixes, new features, performance improvements, and documentation updates.

---

## Table of Contents

- [Code of Conduct](#code-of-conduct)
- [Getting Started](#getting-started)
- [How to Contribute](#how-to-contribute)
   - [Reporting Bugs](#reporting-bugs)
   - [Suggesting Features](#suggesting-features)
   - [Submitting a Pull Request](#submitting-a-pull-request)
- [Development Setup](#development-setup)
- [Coding Guidelines](#coding-guidelines)
- [Commit Message Convention](#commit-message-convention)
- [License](#license)

---

## Code of Conduct

This project follows our [Code of Conduct](CODE_OF_CONDUCT.md). By participating, you agree to abide by its terms.

---

## Getting Started

1. Fork the repository on GitHub.
2. Clone your fork locally:
   ```bash
   git clone <your-fork-url>
   cd just_arduino_admin
   ```
3. Install dependencies:
   ```bash
   cd packages/just_arduino_link
   flutter pub get
   ```
4. Run checks before starting work:
   ```bash
   flutter test
   flutter analyze
   ```

---

## How to Contribute

### Reporting Bugs

Before opening an issue, please:
- Search [existing issues](../../issues) to avoid duplicates.
- Confirm the bug is reproducible on the latest version.

When opening a bug report, include:
- A clear, descriptive title.
- Steps to reproduce the problem.
- Expected vs. actual behaviour.
- Flutter and Dart SDK versions (`flutter --version`).
- A minimal code sample or link to a reproduction repo if possible.

### Suggesting Features

- Open a [GitHub Discussion](../../discussions) or issue labelled **`enhancement`**.
- Describe the problem your feature solves and how you'd like it to behave.
- Check that the feature aligns with this package's scope (cross-platform Arduino communication for Flutter apps).

### Submitting a Pull Request

1. Create a topic branch from `main`:
   ```bash
   git checkout -b feat/my-new-feature
   ```
2. Make your changes, following the [Coding Guidelines](#coding-guidelines).
3. Add or update tests for any changed behaviour.
4. Ensure all tests pass:
   ```bash
   flutter test
   flutter analyze
   ```
5. Commit with a [conventional commit message](#commit-message-convention).
6. Push to your fork and open a Pull Request against `main`.
7. Fill in the PR template and describe what changed and why.
8. Address any review feedback promptly.

> **Small PRs are easier to review.** If your change is large, consider opening an issue first to discuss the approach.

---

## Development Setup

| Tool | Minimum version | Recommended version |
|------|-----------------|---------------------|
| Flutter | 3.10.0 | Latest stable |
| Dart SDK | 3.11.0 | 3.11.x |

This directory is a Flutter plugin package used by the admin app in the workspace root.

```bash
# Run the admin app (from workspace root)
flutter run

# Run tests (from packages/just_arduino_link)
flutter test

# Lint
flutter analyze
```

---

## Coding Guidelines

- Follow the official [Dart style guide](https://dart.dev/guides/language/effective-dart/style).
- All public APIs must have doc comments (`///`).
- Prefer `const` constructors wherever possible.
- Do not introduce new dependencies without prior discussion in an issue.
- Keep Dart, native C++ (`src/`), and platform channel code (`android/`, `ios/`) aligned.
- Match the existing file and folder structure.

---

## Commit Message Convention

We use [Conventional Commits](https://www.conventionalcommits.org/):

```
<type>(<scope>): <short summary>
```

| Type | When to use |
|------|-------------|
| `feat` | New feature |
| `fix` | Bug fix |
| `docs` | Documentation only |
| `refactor` | Code change that neither fixes a bug nor adds a feature |
| `test` | Adding or updating tests |
| `chore` | Build process, tooling, dependencies |

Examples:
```
feat(serial): add timeout support for read operations
fix(cobs): handle edge-case zero-byte payload framing
docs(contributing): add development setup section
```

---

## License

By contributing to Just Arduino Link, you agree that your contributions will be licensed under the [BSD-3-Clause License](LICENSE).
