# 193 UN members + 2 observer states (Holy See, Palestine). ISO 3166-1 alpha-2.
# The original 10 Signature countries keep their legacy ids.
WORLD = [
("AF","Afghanistan"),("AL","Albania"),("DZ","Algeria"),("AD","Andorra"),("AO","Angola"),("AG","Antigua and Barbuda"),("AR","Argentina"),("AM","Armenia"),("AU","Australia"),("AT","Austria"),("AZ","Azerbaijan"),
("BS","Bahamas"),("BH","Bahrain"),("BD","Bangladesh"),("BB","Barbados"),("BY","Belarus"),("BE","Belgium"),("BZ","Belize"),("BJ","Benin"),("BT","Bhutan"),("BO","Bolivia"),("BA","Bosnia and Herzegovina"),("BW","Botswana"),("BR","Brazil"),("BN","Brunei"),("BG","Bulgaria"),("BF","Burkina Faso"),("BI","Burundi"),
("CV","Cabo Verde"),("KH","Cambodia"),("CM","Cameroon"),("CA","Canada"),("CF","Central African Republic"),("TD","Chad"),("CL","Chile"),("CN","China"),("CO","Colombia"),("KM","Comoros"),("CG","Congo"),("CD","DR Congo"),("CR","Costa Rica"),("CI","Côte d'Ivoire"),("HR","Croatia"),("CU","Cuba"),("CY","Cyprus"),("CZ","Czechia"),
("DK","Denmark"),("DJ","Djibouti"),("DM","Dominica"),("DO","Dominican Republic"),("EC","Ecuador"),("EG","Egypt"),("SV","El Salvador"),("GQ","Equatorial Guinea"),("ER","Eritrea"),("EE","Estonia"),("SZ","Eswatini"),("ET","Ethiopia"),
("FJ","Fiji"),("FI","Finland"),("FR","France"),("GA","Gabon"),("GM","Gambia"),("GE","Georgia"),("DE","Germany"),("GH","Ghana"),("GR","Greece"),("GD","Grenada"),("GT","Guatemala"),("GN","Guinea"),("GW","Guinea-Bissau"),("GY","Guyana"),
("HT","Haiti"),("VA","Holy See"),("HN","Honduras"),("HU","Hungary"),("IS","Iceland"),("IN","India"),("ID","Indonesia"),("IR","Iran"),("IQ","Iraq"),("IE","Ireland"),("IL","Israel"),("IT","Italy"),
("JM","Jamaica"),("JP","Japan"),("JO","Jordan"),("KZ","Kazakhstan"),("KE","Kenya"),("KI","Kiribati"),("KW","Kuwait"),("KG","Kyrgyzstan"),("LA","Laos"),("LV","Latvia"),("LB","Lebanon"),("LS","Lesotho"),("LR","Liberia"),("LY","Libya"),("LI","Liechtenstein"),("LT","Lithuania"),("LU","Luxembourg"),
("MG","Madagascar"),("MW","Malawi"),("MY","Malaysia"),("MV","Maldives"),("ML","Mali"),("MT","Malta"),("MH","Marshall Islands"),("MR","Mauritania"),("MU","Mauritius"),("MX","Mexico"),("FM","Micronesia"),("MD","Moldova"),("MC","Monaco"),("MN","Mongolia"),("ME","Montenegro"),("MA","Morocco"),("MZ","Mozambique"),("MM","Myanmar"),
("NA","Namibia"),("NR","Nauru"),("NP","Nepal"),("NL","Netherlands"),("NZ","New Zealand"),("NI","Nicaragua"),("NE","Niger"),("NG","Nigeria"),("KP","North Korea"),("MK","North Macedonia"),("NO","Norway"),("OM","Oman"),
("PK","Pakistan"),("PW","Palau"),("PS","Palestine"),("PA","Panama"),("PG","Papua New Guinea"),("PY","Paraguay"),("PE","Peru"),("PH","Philippines"),("PL","Poland"),("PT","Portugal"),("QA","Qatar"),("RO","Romania"),("RU","Russia"),("RW","Rwanda"),
("KN","Saint Kitts and Nevis"),("LC","Saint Lucia"),("VC","Saint Vincent and the Grenadines"),("WS","Samoa"),("SM","San Marino"),("ST","São Tomé and Príncipe"),("SA","Saudi Arabia"),("SN","Senegal"),("RS","Serbia"),("SC","Seychelles"),("SL","Sierra Leone"),("SG","Singapore"),("SK","Slovakia"),("SI","Slovenia"),("SB","Solomon Islands"),("SO","Somalia"),("ZA","South Africa"),("KR","South Korea"),("SS","South Sudan"),("ES","Spain"),("LK","Sri Lanka"),("SD","Sudan"),("SR","Suriname"),("SE","Sweden"),("CH","Switzerland"),("SY","Syria"),
("TJ","Tajikistan"),("TZ","Tanzania"),("TH","Thailand"),("TL","Timor-Leste"),("TG","Togo"),("TO","Tonga"),("TT","Trinidad and Tobago"),("TN","Tunisia"),("TR","Turkey"),("TM","Turkmenistan"),("TV","Tuvalu"),
("UG","Uganda"),("UA","Ukraine"),("AE","United Arab Emirates"),("GB","United Kingdom"),("US","United States"),("UY","Uruguay"),("UZ","Uzbekistan"),("VU","Vanuatu"),("VE","Venezuela"),("VN","Vietnam"),("YE","Yemen"),("ZM","Zambia"),("ZW","Zimbabwe"),
]
LEGACY = {"NG":"nigeria","GH":"ghana","JM":"jamaica","IN":"india","IT":"italy","JP":"japan","MX":"mexico","TR":"turkey","MA":"morocco","GB":"uk"}
import re, unicodedata
def cid(iso, name):
    if iso in LEGACY: return LEGACY[iso]
    s = unicodedata.normalize('NFKD', name).encode('ascii','ignore').decode().lower()
    return re.sub(r'[^a-z0-9]+','-',s).strip('-')
def flag(iso): return ''.join(chr(0x1F1E6 + ord(c) - 65) for c in iso)
if __name__ == '__main__':
    print(len(WORLD), len({c for c,_ in WORLD}))
    others=[(i,n,cid(i,n)) for i,n in WORLD if i not in LEGACY]
    print(len(others))
    import json,sys
    json.dump(others, open(sys.argv[1],'w'), ensure_ascii=False) if len(sys.argv)>1 else None
