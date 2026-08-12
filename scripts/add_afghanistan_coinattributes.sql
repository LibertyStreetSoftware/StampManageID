BEGIN IMMEDIATE;

CREATE TEMP TABLE afghanistan_candidates (
  Denomination TEXT NOT NULL,
  Type TEXT NOT NULL,
  TypeYears TEXT NOT NULL,
  DenomWeight INTEGER NOT NULL,
  FaceValue REAL NOT NULL
);

INSERT INTO afghanistan_candidates VALUES
('1 pul','Muhammed Nadir Shah','1931',10,0.01),
('2 puls','Amanullah','1925-1926',20,0.02),
('2 puls','Muhammed Nadir Shah - 1930-1931','1930-1931',20,0.02),
('2 puls','Muhammed Nadir Shah - 1932-1935','1932-1935',20,0.02),
('2 puls','Muhammed Zahir Shah','1937',20,0.02),
('3 puls','Muhammed Zahir Shah','1937',30,0.03),
('5 puls','Amanullah','1925-1926',50,0.05),
('5 puls','Muhammed Nadir Shah - 1931-1932','1931-1932',50,0.05),
('5 puls','Muhammed Nadir Shah - 1932-1935','1932-1935',50,0.05),
('5 puls','Muhammed Zahir Shah','1937',50,0.05),
('10 puls','Amanullah','1925-1927',100,0.10),
('10 puls','Muhammed Nadir Shah - 1930-1931','1930-1931',100,0.10),
('10 puls','Muhammed Nadir Shah - 1932-1935','1932-1935',100,0.10),
('10 puls','Muhammed Zahir Shah','1937',100,0.10),
('20 puls','Amanullah','1925-1926',200,0.20),
('20 puls','Muhammed Nadir Shah','1930-1931',200,0.20),
('25 puls','Muhammed Nadir Shah','1929-1930',250,0.25),
('25 puls','Muhammed Zahir Shah - 1933-1937','1933-1937',250,0.25),
('25 puls','Muhammed Zahir Shah - 1937','1937',250,0.25),
('25 puls','Muhammed Zahir Shah - 1951-1954','1951-1954',250,0.25),
('25 puls','Muhammed Zahir Shah - 1952','1952',250,0.25),
('25 puls','Muhammed Zahir Shah (reeded edge)','1952-1953',250,0.25),
('25 puls','Muhammed Zahir Shah (smooth edge)','1952-1955',250,0.25),
('25 puls','Republic','1973',250,0.25),
('25 puls','Democratic Republic - 1978','1978',250,0.25),
('25 puls','Democratic Republic - 1980','1980',250,0.25),
('50 puls','Muhammed Zahir Shah (small type)','1951',500,0.50),
('50 puls','Muhammed Zahir Shah (large type)','1951',500,0.50),
('50 puls','Muhammed Zahir Shah','1952-1955',500,0.50),
('50 puls','Republic','1973',500,0.50),
('50 puls','Democratic Republic - 1978','1978',500,0.50),
('50 puls','Democratic Republic - 1980','1980',500,0.50),
('½ afghani','Amanullah - 1925-1927','1925-1927',500,0.50),
('½ afghani','Amanullah - 1928','1928',500,0.50),
('½ afghani','Muhammed Nadir Shah - 1929-1931','1929-1931',500,0.50),
('½ afghani','Muhammed Nadir Shah - 1931-1933','1931-1933',500,0.50),
('½ afghani','Muhammed Zahir Shah - 1933-1937','1933-1937',500,0.50),
('½ afghani','Muhammed Zahir Shah - 1952-1953','1952-1953',500,0.50),
('1 afghani','Amanullah','1925-1927',1000,1.0),
('1 afghani','Muhammed Nadir Shah - 1929-1931','1929-1931',1000,1.0),
('1 afghani','Muhammed Nadir Shah - 1931','1931',1000,1.0),
('1 afghani','Muhammed Zahir Shah','1961',1000,1.0),
('1 afghani','Democratic Republic - 1978','1978',1000,1.0),
('1 afghani','Democratic Republic - 1980','1980',1000,1.0),
('1 afghani','Islamic Republic','2004-2005',1000,1.0),
('2 afghanis','Muhammed Zahir Shah - 1958','1958',2000,2.0),
('2 afghanis','Muhammed Zahir Shah - 1961','1961',2000,2.0),
('2 afghanis','Democratic Republic - 1978-1979','1978-1979',2000,2.0),
('2 afghanis','Democratic Republic - 1980','1980',2000,2.0),
('2 afghanis','Islamic Republic','2004-2005',2000,2.0),
('2½ afghanis','Amanullah','1926-1927',2500,2.5),
('5 afghanis','Muhammed Zahir Shah - 1958','1958',5000,5.0),
('5 afghanis','Muhammed Zahir Shah - 1961','1961',5000,5.0),
('5 afghanis','Republic','1973',5000,5.0),
('5 afghanis','Democratic Republic - 1978','1978',5000,5.0),
('5 afghanis','Democratic Republic - 1980','1980',5000,5.0),
('5 afghanis','FAO - World Food Day','1981',5000,5.0),
('5 afghanis','Islamic Republic','2004-2005',5000,5.0),
('10 afghanis','Muhammed Zahir Shah','1957',10000,10.0),
('20 afghanis','Muhammed Nadir Shah','1929-1931',20000,20.0);

INSERT INTO COINATTRIBUTES (
  TypeID, AddedByUser, Country, Denomination, Type, TypeYears,
  DenomWeight, "Order", Created, LastModified, FaceValue, CountryID, guidID
)
SELECT
  abs(random() % 2000000000) + 1,
  1,
  'Afghanistan',
  c.Denomination,
  c.Type,
  c.TypeYears,
  c.DenomWeight,
  CAST(substr(c.TypeYears, 1, 4) AS INTEGER),
  strftime('%Y-%m-%d %H:%M:%S', 'now'),
  strftime('%Y-%m-%d %H:%M:%S', 'now'),
  c.FaceValue,
  400,
  lower(substr(hex(randomblob(16)),1,8) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,12))
FROM afghanistan_candidates c
WHERE EXISTS (
  SELECT 1 FROM Denominations d
  WHERE d.CountryID = 400
    AND lower(d.DenominationName) = lower(c.Denomination)
)
AND NOT EXISTS (
  SELECT 1 FROM COINATTRIBUTES a
  WHERE a.CountryID = 400
    AND lower(trim(a.Denomination)) = lower(trim(c.Denomination))
    AND lower(trim(a.Type)) = lower(trim(c.Type))
);

DROP TABLE afghanistan_candidates;
COMMIT;
