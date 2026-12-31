#!/usr/bin/env python3
"""Validate the checked-in resources. Legacy JSON seeds must never overwrite native text."""
from localization_audit import main

if __name__ == "__main__":
    raise SystemExit(main())
