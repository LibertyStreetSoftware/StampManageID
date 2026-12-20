"""Copy Access data to SQLite using Java 17 and Jackcess (4.0.7).

Example: python3 convert_stampdata.py STAMPDATA.MDB StampData.db cerveau.db --classpath 'lib/*'
Put jackcess, commons-lang3 and commons-logging jars in lib. Supply new output paths.
Keep the full copy private. Only cerveau.db belongs in the app.
"""
import argparse
import base64
from pathlib import Path
import sqlite3
import subprocess
import tempfile


def string(raw):
    return base64.b64decode(raw, validate=True).decode('utf8')


def quote(name):
    return '"' + name.replace('"', '""') + '"'


# Store money as exact decimal text, dates as local ISO 8601 and binary as bytes.
columns = {
    'LONG': ('INTEGER', int), 'INT': ('INTEGER', int), 'BYTE': ('INTEGER', int),
    'BOOLEAN': ('INTEGER', int), 'TEXT': ('TEXT', string), 'MEMO': ('TEXT', string),
    'SHORT_DATE_TIME': ('TEXT', string), 'MONEY': ('TEXT', bytes.decode),
    'OLE': ('BLOB', base64.b64decode), 'BINARY': ('BLOB', base64.b64decode),
    'DOUBLE': ('REAL', float), 'FLOAT': ('REAL', float)
}


def copy_tables(db, stream):
    for line in stream:
        kind, name, expected, *fields = line.rstrip(b'\r\n').split(b'\t')
        assert kind == b'T'
        name = string(name)
        definitions, decode = [], []
        for field in fields:
            key, access_type = field.split(b':')
            sql_type, convert = columns[access_type.decode()]
            definitions.append(quote(string(key)) + ' ' + sql_type)
            decode.append(convert)
        db.execute(f"CREATE TABLE {quote(name)} ({','.join(definitions)})")
        insert = f"INSERT INTO {quote(name)} VALUES ({','.join(['?'] * len(fields))})"
        for row in stream:
            tag, *values = row.rstrip(b'\r\n').split(b'\t')
            if tag == b'E':
                break
            if tag != b'R' or len(values) != len(decode):
                raise ValueError(f"Invalid row in {name}")
            db.execute(insert, [None if raw == b'-' else fn(raw) for fn, raw in zip(decode, values)])
        else:
            raise ValueError(f"Incomplete export of {name}")
        total = db.execute(f"SELECT COUNT(*) FROM {quote(name)}").fetchone()[0]
        if total != int(values[0]):
            raise ValueError(f"Row count mismatch in {name}")
        print(f"{name}: {total} rows (Access header {int(expected)})", flush=True)


def index_full(db):
    db.executescript("""
        CREATE INDEX VarietiesID ON Varieties(VarietyID);
        CREATE INDEX VarietiesScott ON Varieties(CountryID, ScottNum);
        CREATE INDEX VarietiesType ON Varieties(TypeID, ScottNum);
        CREATE INDEX TypeLookup ON Types(TypeID);
        CREATE INDEX CountryLookup ON Countries(CountryID);
    """)


def make_catalog(db):
    # The full conversion can also be opened read-only to regenerate just the app catalog.
    db.executescript("""
        CREATE TABLE mobile.Countries AS SELECT CountryID, CountryName FROM main.Countries;
        CREATE TABLE mobile.Types AS SELECT TypeID, CountryID, Description FROM main.Types;
        CREATE TABLE mobile.Varieties AS
            SELECT VarietyID, CountryID, TypeID, ScottNum, YearIssued, DescriptiveName, Series,
                   VarietyDenomination, Perforation, Gum, Color, OtherTextOnStamp,
                   Watermark, Variety, Paper
              FROM main.Varieties ORDER BY CountryID, YearIssued, ScottNum;
        CREATE INDEX mobile.CountryLookup ON Varieties(CountryID);
        PRAGMA mobile.user_version = 2;
    """)
    for table in ('Countries', 'Types', 'Varieties'):
        counts = [db.execute(f'SELECT COUNT(*) FROM {schema}.{table}').fetchone()
                  for schema in ('main', 'mobile')]
        if counts[0] != counts[1]:
            raise ValueError(f"Missing rows in mobile.{table}")
    for schema in ('main', 'mobile'):
        if db.execute(f'PRAGMA {schema}.integrity_check').fetchall() != [('ok',)]:
            raise ValueError(f"Integrity check failed for {schema}")


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument('source', type=Path)
    p.add_argument('full', type=Path)
    p.add_argument('mobile', type=Path)
    p.add_argument('--classpath', required=True)
    args = p.parse_args()
    if args.full.exists() or args.mobile.exists() or args.full.resolve() == args.mobile.resolve():
        p.error("Choose two unused output filenames")
    with tempfile.TemporaryDirectory(dir=args.full.parent) as tmp:
        full = Path(tmp) / 'full.db'
        mobile = Path(tmp) / 'mobile.db'
        db = sqlite3.connect(full)
        db.execute('ATTACH DATABASE ? AS mobile', (str(mobile),))
        command = ['java', '-Xmx512m', '-cp', args.classpath, str(Path(__file__).with_name('ReadStampData.java')), str(args.source)]
        try:
            with subprocess.Popen(command, stdout=subprocess.PIPE) as reader, db:
                try:
                    copy_tables(db, reader.stdout)
                finally:
                    reader.stdout.close()
                if reader.wait():
                    raise RuntimeError('Could not read the entire Access database')
            index_full(db)
            make_catalog(db)
        finally:
            db.close()
        for path, output in [(full, args.full), (mobile, args.mobile)]:
            path.chmod(0o600)
            path.rename(output)


if __name__ == '__main__':
    main()
