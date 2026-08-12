BEGIN IMMEDIATE;

CREATE TEMP TABLE albania_candidates (
  Denomination TEXT NOT NULL,
  Type TEXT NOT NULL,
  TypeYears TEXT NOT NULL,
  DenomWeight INTEGER NOT NULL,
  FaceValue REAL NOT NULL
);

INSERT INTO albania_candidates VALUES
('1 qindar','Zog I','1935',10,0.01),
('2 qindarka','Zog I','1935',20,0.02),
('5 qindarka','Zog I - 1926','1926',50,0.05),
('5 qindarka','Victor Emmanuel III','1940-1941',50,0.05),
('5 qindarka','Socialist Republic - 1964','1964',50,0.05),
('5 qindarka','Liberation','1969',50,0.05),
('5 qindarka','Socialist Republic - 1988','1988',50,0.05),
('10 qindarka','Zog I - 1926','1926',100,0.10),
('10 qindarka','Victor Emmanuel III','1940-1941',100,0.10),
('10 qindarka','Socialist Republic - 1964','1964',100,0.10),
('10 qindarka','Liberation','1969',100,0.10),
('10 qindarka','Socialist Republic - 1988','1988',100,0.10),
('20 qindarka','Victor Emmanuel III','1939-1941',200,0.20),
('20 qindarka','Socialist Republic - 1964','1964',200,0.20),
('20 qindarka','Liberation','1969',200,0.20),
('20 qindarka','Socialist Republic - 1988','1988',200,0.20),
('50 qindarka','Socialist Republic - 1964','1964',500,0.50),
('50 qindarka','Liberation','1969',500,0.50),
('50 qindarka','Socialist Republic - 1988','1988',500,0.50),
('½ lek','Zog I - 1926','1926',500,0.50),
('½ lek','Zog I - 1930-1931','1930-1931',500,0.50),
('½ lek','Victor Emmanuel III','1939-1941',500,0.50),
('½ lek','People''s Republic','1947-1957',500,0.50),
('1 lek','Zog I','1926-1931',1000,1.0),
('1 lek','Victor Emmanuel III','1939-1941',1000,1.0),
('1 lek','People''s Republic','1947-1957',1000,1.0),
('1 lek','Socialist Republic - 1964','1964',1000,1.0),
('1 lek','Liberation','1969',1000,1.0),
('1 lek','Socialist Republic - 1988 (aluminium bronze)','1988',1000,1.0),
('1 lek','Socialist Republic - 1988 (aluminium)','1988',1000,1.0),
('1 lek','Republic - Non-magnetic','1996',1000,1.0),
('1 lek','Republic - Magnetic','2008-2013',1000,1.0),
('2 lekë','Victor Emmanuel III','1939-1941',2000,2.0),
('2 lekë','People''s Republic','1947-1957',2000,2.0),
('2 lekë','Liberation','1989',2000,2.0),
('2 lekë','Socialist Republic','1989',2000,2.0),
('5 lekë','Victor Emmanuel III','1939',5000,5.0),
('5 lekë','People''s Republic','1947-1957',5000,5.0),
('5 lekë','Republic - Magnetic','1995-2023',5000,5.0),
('10 lekë','Victor Emmanuel III','1939',10000,10.0),
('10 lekë','Republic - Non-magnetic','1996-2000',10000,10.0),
('10 lekë','Republic - Magnetic','2009-2024',10000,10.0),
('20 lekë','Republic - Non-magnetic','1996-2000',20000,20.0),
('20 lekë','Republic - Magnetic','2012-2024',20000,20.0),
('50 lekë','Republic','1996-2024',50000,50.0),
('50 lekë','Albanian Antiquity','2003',50000,50.0),
('100 lekë','Republic','2000-2023',100000,100.0);

INSERT INTO COINATTRIBUTES (
  TypeID, AddedByUser, Country, Denomination, Type, TypeYears,
  DenomWeight, "Order", Created, LastModified, FaceValue, CountryID, guidID
)
SELECT
  abs(random() % 2000000000) + 1,
  1,
  'Albania',
  c.Denomination,
  c.Type,
  c.TypeYears,
  c.DenomWeight,
  CAST(substr(c.TypeYears, 1, 4) AS INTEGER),
  strftime('%Y-%m-%d %H:%M:%S', 'now'),
  strftime('%Y-%m-%d %H:%M:%S', 'now'),
  c.FaceValue,
  500,
  lower(substr(hex(randomblob(16)),1,8) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,12))
FROM albania_candidates c
WHERE EXISTS (
  SELECT 1 FROM Denominations d
  WHERE d.CountryID = 500
    AND lower(d.DenominationName) = lower(c.Denomination)
)
AND NOT EXISTS (
  SELECT 1 FROM COINATTRIBUTES a
  WHERE a.CountryID = 500
    AND lower(trim(a.Denomination)) = lower(trim(c.Denomination))
    AND lower(trim(a.Type)) = lower(trim(c.Type))
);

DROP TABLE albania_candidates;
COMMIT;
