# CHANGELOG

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## Unreleased

## 0.1.0 - 2026-12-15

- Read a `MultiArray` snapshot or a live `MultiArrayBuffer` in row-major order.
- Evaluate a Gangline pipeline directly into a new `MultiArray` using a
  synchronous or asynchronous backend.
- Write to initialised buffers and use paired read and write endpoints for
  reusable workspaces, including reduction scratch storage.
