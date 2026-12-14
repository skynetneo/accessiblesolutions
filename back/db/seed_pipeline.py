"""
back/db/seed_pipeline.py

Pipeline for importing expert-authored curriculum seeds into the database.

Usage:
    uv run db/seed_pipeline.py /path/to/seeds [--curriculum comptia_a_plus]

This script reads all .txt files in the given directory, parses them using
seed_parser.py, and upserts them into the seed_items Supabase table.
"""

from __future__ import annotations

import argparse
import asyncio
from pathlib import Path
from tqdm import tqdm

from db.client import get_async_client
from db.seed_parser import parse_seed_file


async def run_pipeline(seeds_dir: Path, override_curriculum: str | None = None):
    """Parse all seed files in a directory and upsert them to Supabase."""
    if not seeds_dir.exists() or not seeds_dir.is_dir():
        raise ValueError(f"Directory not found: {seeds_dir}")
    
    print(f"Scanning {seeds_dir} for .txt seed files...")
    seed_files = sorted(seeds_dir.glob("**/*.txt"))
    
    if not seed_files:
        raise ValueError(f"No .txt seed files found in {seeds_dir}")

    total_items = 0

    print("Parsing files...")
    # Read and parse everything locally first
    all_seeds = []
    seen_ids: set[str] = set()
    for filepath in tqdm(seed_files):
        items = parse_seed_file(filepath)
        for item in items:
            if item.seed_id in seen_ids:
                raise ValueError(f"Duplicate SEED_ID {item.seed_id!r} in {filepath}")
            seen_ids.add(item.seed_id)
            if override_curriculum:
                item.curriculum_id = override_curriculum
        all_seeds.extend(items)

    if not all_seeds:
        raise ValueError("No valid seed items found in the parsed files")

    print(f"\nParsed {len(all_seeds)} total seed items.")
    print("Upserting to Supabase (seed_items table)...")
    client = await get_async_client()

    # Batch upsert to Supabase
    BATCH_SIZE = 50
    for i in tqdm(range(0, len(all_seeds), BATCH_SIZE)):
        batch = all_seeds[i : i + BATCH_SIZE]
        
        # Convert objects to dicts matching the DB schema
        db_rows = []
        for item in batch:
            row = item.to_dict()
            # If your Supabase schema uses JSONB for choices, ensure it's a list.
            db_rows.append(row)
            
        # Earlier batches may have committed; stable IDs make a retry safe.
        await client.table("seed_items").upsert(
            db_rows,
            on_conflict="seed_id",
        ).execute()
        total_items += len(batch)

    print(f"\nPipeline complete! Successfully upserted {total_items} items.")


def main():
    parser = argparse.ArgumentParser(description="Praxis Seed Sync Pipeline")
    parser.add_argument("seeds_dir", type=str, help="Directory containing .txt seed files")
    parser.add_argument(
        "--curriculum", 
        type=str, 
        help="Override curriculum_id for all imported seeds (e.g. 'comptia_a_plus')"
    )
    args = parser.parse_args()

    asyncio.run(run_pipeline(Path(args.seeds_dir), args.curriculum))


if __name__ == "__main__":
    main()
