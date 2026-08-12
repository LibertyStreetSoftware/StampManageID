BEGIN IMMEDIATE;

CREATE TEMP TABLE algeria_candidates (
  Denomination TEXT NOT NULL,
  Type TEXT NOT NULL,
  TypeYears TEXT NOT NULL,
  DenomWeight INTEGER NOT NULL,
  FaceValue REAL NOT NULL
);

INSERT INTO algeria_candidates VALUES
('20 francs','Turin','1949-1956',20000,20.0),
('50 francs','Turin','1949',50000,50.0),
('100 francs','Turin','1950-1952',100000,100.0),
('1 centime','People''s Democratic Republic - 1964','1964',10,0.01),
('2 centimes','People''s Democratic Republic - 1964','1964',20,0.02),
('5 centimes','People''s Democratic Republic - 1964','1964',50,0.05),
('5 centimes','FAO - 1st Quadrennial Plan','1970',50,0.05),
('5 centimes','FAO - 2nd Quadrennial Plan','1974',50,0.05),
('5 centimes','FAO - 3rd Quinquennial Plan','1980',50,0.05),
('5 centimes','FAO - 2nd Quinquennial Plan','1985',50,0.05),
('10 centimes','People''s Democratic Republic - 1964','1964',100,0.10),
('10 centimes','People''s Democratic Republic - 1984 issue','1984-1989',100,0.10),
('20 centimes','People''s Democratic Republic - 1964','1964',200,0.20),
('20 centimes','FAO - Agricultural Revolution','1972',200,0.20),
('20 centimes','FAO - Increase of Animal Resources - 1975','1975',200,0.20),
('20 centimes','FAO - Increase of Animal Resources - 1987','1987',200,0.20),
('50 centimes','People''s Democratic Republic - 1964','1964',500,0.50),
('50 centimes','People''s Democratic Republic - 1971 issue','1971-1973',500,0.50),
('50 centimes','Sétif Massacre','1975',500,0.50),
('50 centimes','Hijra','1980',500,0.50),
('50 centimes','Constitution','1988',500,0.50),
('¼ dinar','Republic - 1992 issue','1992-2011',250,0.25),
('½ dinar','Republic - 1992 issue','1992-2000',500,0.50),
('1 dinar','People''s Democratic Republic - 1964','1964',1000,1.0),
('1 dinar','FAO - Land Reform','1972',1000,1.0),
('1 dinar','20th Anniversary of Independence','1983',1000,1.0),
('1 dinar','25th Anniversary of Independence','1987',1000,1.0),
('1 dinar','Republic - 1992 issue','1992-2017',1000,1.0),
('2 dinars','Republic - 1992 issue','1992-2011',2000,2.0),
('5 dinars','10th Anniversary of Independence','1972',5000,5.0),
('5 dinars','20th Anniversary of Revolution','1974',5000,5.0),
('5 dinars','30th Anniversary of Revolution','1984',5000,5.0),
('5 dinars','Republic - 1992 issue','1992-2024',5000,5.0),
('10 dinars','People''s Democratic Republic - 1979 issue','1979-1981',10000,10.0),
('10 dinars','Republic - Bimetallic','1992-2022',10000,10.0),
('10 dinars','Republic - Stainless Steel','2023-2025',10000,10.0),
('20 dinars','Republic - Bimetallic','1992-2025',20000,20.0),
('50 dinars','Republic - Bimetallic','1992-2021',50000,50.0),
('50 dinars','40th Anniversary of Revolution','1994',50000,50.0),
('50 dinars','50th Anniversary of Revolution','2004',50000,50.0),
('50 dinars','Hassiba Ben Bouali','2022-2025',50000,50.0),
('100 dinars','Republic - Bimetallic','1992-2018',100000,100.0),
('100 dinars','40th Anniversary of Independence','2002',100000,100.0),
('100 dinars','Satellite Alcomsat-1','2018-2020',100000,100.0),
('100 dinars','Ali Ammar','2021-2025',100000,100.0),
('200 dinars','50th Anniversary of Independence','2012-2019',200000,200.0),
('200 dinars','Ahmed Zabana','2020-2025',200000,200.0),
('200 dinars','60th Anniversary of Independence','2022',200000,200.0);

INSERT INTO COINATTRIBUTES (
  TypeID, AddedByUser, Country, Denomination, Type, TypeYears,
  DenomWeight, "Order", Created, LastModified, FaceValue, CountryID, guidID
)
SELECT
  abs(random() % 2000000000) + 1,
  1,
  'Algeria',
  c.Denomination,
  c.Type,
  c.TypeYears,
  c.DenomWeight,
  CAST(substr(c.TypeYears, 1, 4) AS INTEGER),
  strftime('%Y-%m-%d %H:%M:%S', 'now'),
  strftime('%Y-%m-%d %H:%M:%S', 'now'),
  c.FaceValue,
  600,
  lower(substr(hex(randomblob(16)),1,8) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,4) || '-' ||
        substr(hex(randomblob(16)),1,12))
FROM algeria_candidates c
WHERE EXISTS (
  SELECT 1 FROM Denominations d
  WHERE d.CountryID = 600
    AND lower(d.DenominationName) = lower(c.Denomination)
)
AND NOT EXISTS (
  SELECT 1 FROM COINATTRIBUTES a
  WHERE a.CountryID = 600
    AND lower(trim(a.Denomination)) = lower(trim(c.Denomination))
    AND lower(trim(a.Type)) = lower(trim(c.Type))
);

DROP TABLE algeria_candidates;
COMMIT;
