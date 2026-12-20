"""Build a new, empty iOS collection seed with reference data from a converted StampData.db.

Usage: python3 refresh_stamp_seed.py app-seed.db StampData.db updated-seed.db
Use the seed in Resources. Never use a collector's saved database as a seed.
"""
from pathlib import Path
import sqlite3
import sys
import tempfile


def refresh(seed, source, output):
    if output.exists():
        raise FileExistsError(output)
    with tempfile.TemporaryDirectory(dir=output.parent) as tmp:
        new_file = Path(tmp) / "seed.db"
        db = sqlite3.connect(new_file)
        base = sqlite3.connect(seed.resolve().as_uri() + '?mode=ro', uri=True)
        try:
            tables = {name for name, in base.execute(
                "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'")}
            if tables != {'Collections', 'Countries', 'Types', 'StampPrefixes', 'StampAlbums', 'DatabaseVersion'}:
                raise ValueError('Unrecognized app seed')
            base.backup(db)
            db.execute('ATTACH DATABASE ? AS catalog', (source.resolve().as_uri() + '?mode=ro',))
            with db:
                for table in ('Countries', 'Types', 'StampPrefixes', 'DatabaseVersion'):
                    fields = [r[1] for r in db.execute(f'PRAGMA main.table_info({table})') if r[1] != 'CreatedBy']
                    columns = ','.join(f'"{field}"' for field in fields)
                    select = ','.join(f'c."{field}"' for field in fields)
                    db.execute(f'DELETE FROM main.{table}')
                    db.execute(f'INSERT INTO main.{table} ({columns}) SELECT {select} FROM catalog.{table} c')
                    print(table, db.execute(f'SELECT COUNT(*) FROM main.{table}').fetchone()[0])
            db.execute('VACUUM')
            if db.execute('PRAGMA main.integrity_check').fetchall() != [('ok',)]:
                raise ValueError('Invalid seed')
        finally:
            db.close()
            base.close()
        new_file.rename(output)


if __name__ == '__main__':
    refresh(*map(Path, sys.argv[1:]))
