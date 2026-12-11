"""
Bereitet die Rohdaten aus Project/Daten für den Import in Oracle auf.

Liest die BioGRID-, OMA- und Essentialitäts-Dateien, vergibt die Surrogat-
Schlüssel (gene_id, type_id, method_id) und schreibt pro Tabelle eine CSV-Datei
nach Project/Import/csv. Die CSVs werden danach in DataGrip in die mit
SQL/01_create_tables.sql angelegten Tabellen importiert (Reihenfolge siehe
README im Import-Ordner).

Aufruf:  python3 Project/Import/prepare_data.py
"""

import csv
import html
import re
from pathlib import Path

BASE = Path(__file__).resolve().parent
DATA = BASE.parent / "Daten"
OUT = BASE / "csv"

SL_FILE = DATA / "BIOGRID-SYSTEM-Synthetic_Lethality-5.0.263.tab3.txt"
ECOLI_FILE = DATA / "BIOGRID-ORGANISM-Escherichia_coli_K12_W3110-4.4.225.mitab.txt"
RAT_FILE = DATA / "BIOGRID-ORGANISM-Rattus_norvegicus-4.4.225.mitab.txt"
ESSENTIAL_FILE = DATA / "G-HumanEssential.tsv"
OMA_RAT_FILE = DATA / "OMA-Pairs_HUMAN-RATNO_2026-11-27_092554.csv"
OMA_ECOLI_FILE = DATA / "OMA-Pairs_HUMAN-ECOBW_2026-11-27_092508.csv"

HUMAN, RAT, ECOLI = 9606, 10116, 316407

ORGANISMS = [
    (HUMAN, "Homo sapiens", "HUMAN"),
    (RAT, "Rattus norvegicus", "RATNO"),
    (ECOLI, "Escherichia coli K-12 W3110", "ECOBW"),
]

# psi_mi_id -> (name, category, severity)
KNOWN_TYPES = {
    "MI:2369": ("synthetic growth defect", "genetic", 1),
    "MI:2373": ("negative genetic interaction", "genetic", 2),
    "MI:2370": ("synthetic lethality", "genetic", 3),
}

PLACEHOLDER_SCORE = "-20.0000002"


# --------------------------------------------------------------------------
# Hilfsfunktionen
# --------------------------------------------------------------------------

def split_multi(value):
    """'a|b|-' -> ['a', 'b'] (leere Werte und '-' fallen weg)."""
    if value in ("", "-"):
        return []
    return [v for v in value.split("|") if v not in ("", "-")]


def parse_psi(value):
    """psi-mi:"MI:0915"(physical association) -> ('MI:0915', 'physical association')."""
    m = re.match(r'psi-mi:"(MI:\d+)"\((.*)\)$', value)
    name = m.group(2).strip('"')
    name = re.sub(r"\s*\(sensu biogrid\)$", "", name)
    return m.group(1), name


def parse_author(value):
    """'"Bailey ML (2015)"' -> ('Bailey ML', 2015)."""
    m = re.match(r'"?(.*?)\s*\((\d{4})\)"?$', value)
    if not m:
        return value.strip('"') or None, None
    return m.group(1), int(m.group(2))


def map_throughput(value):
    parts = {p.split()[0] for p in split_multi(value)}
    if parts == {"High", "Low"}:
        return "Both"
    return parts.pop() if parts else None


# --------------------------------------------------------------------------
# Gen-Verwaltung: ein Gen wird über (taxid, Schlüssel) wiedergefunden
# --------------------------------------------------------------------------

class Genes:
    def __init__(self):
        self.genes = {}            # gene_id -> [taxid, symbol]
        self.lookup = {}           # (taxid, id_type, id_value) -> gene_id
        self.identifiers = set()   # (gene_id, id_type, id_value)
        self.synonyms = set()      # (gene_id, synonym)
        self.next_id = 1

    def find(self, taxid, id_type, id_value):
        return self.lookup.get((taxid, id_type, id_value))

    def find_symbol(self, taxid, symbol):
        return self.lookup.get((taxid, "SYMBOL", symbol.upper()))

    def create(self, taxid, symbol=None):
        gene_id = self.next_id
        self.next_id += 1
        self.genes[gene_id] = [taxid, None]
        if symbol:
            self.set_symbol(gene_id, symbol)
        return gene_id

    def set_symbol(self, gene_id, symbol):
        taxid, current = self.genes[gene_id]
        if current is None and symbol:
            self.genes[gene_id][1] = symbol
            self.lookup.setdefault((taxid, "SYMBOL", symbol.upper()), gene_id)

    def add_id(self, gene_id, id_type, id_value):
        if not id_value or id_value == "-":
            return
        taxid = self.genes[gene_id][0]
        self.identifiers.add((gene_id, id_type, id_value))
        self.lookup.setdefault((taxid, id_type, id_value), gene_id)

    def add_synonym(self, gene_id, synonym):
        if synonym and synonym != self.genes[gene_id][1]:
            self.synonyms.add((gene_id, synonym))

    def get_or_create(self, taxid, entrez, symbol=None):
        gene_id = self.find(taxid, "ENTREZ", entrez)
        if gene_id is None:
            gene_id = self.create(taxid, symbol)
            self.add_id(gene_id, "ENTREZ", entrez)
        else:
            self.set_symbol(gene_id, symbol)
        return gene_id


genes = Genes()
publications = {}        # pubmed_id -> [first_author, year]
types = {}               # psi_mi_id -> [type_id, name, category, severity]
methods = {}             # psi_mi_id -> [method_id, name]
phenotypes = {}          # ontology_id -> name
interactions = []        # dict je Interaktion
interaction_phenotypes = set()
essentiality = {}        # gene_id -> 0/1
essentiality_pubs = set()
orthology = {}           # (human_gene_id, ortholog_gene_id) -> oma_group


def get_type(psi_id, name, category):
    if psi_id not in types:
        known = KNOWN_TYPES.get(psi_id)
        if known:
            name, category, severity = known
        else:
            severity = None
        types[psi_id] = [len(types) + 1, name, category, severity]
    return types[psi_id][0]


def get_method(psi_id, name):
    if psi_id not in methods:
        methods[psi_id] = [len(methods) + 1, name]
    return methods[psi_id][0]


def add_publication(pubmed_id, author=None, year=None):
    pub = publications.setdefault(pubmed_id, [None, None])
    if pub[0] is None and author:
        publications[pubmed_id] = [author, year]


def add_interaction(biogrid_id, gene_a, gene_b, **fields):
    # Paare normalisiert speichern: gene_a_id <= gene_b_id
    if gene_a > gene_b:
        gene_a, gene_b = gene_b, gene_a
    interactions.append(dict(interaction_id=biogrid_id, gene_a_id=gene_a, gene_b_id=gene_b, **fields))


# Typen mit Stufenfolge immer anlegen, auch wenn sie in den Daten nicht vorkommen
for psi in KNOWN_TYPES:
    get_type(psi, None, None)


# --------------------------------------------------------------------------
# 1. BioGRID Synthetic Lethality (tab3) – nur humane Paare
# --------------------------------------------------------------------------

def load_sl():
    with open(SL_FILE, newline="") as f:
        reader = csv.DictReader(f, delimiter="\t")
        sl_type = get_type("MI:2370", None, None)
        for r in reader:
            if r["Organism ID Interactor A"] != str(HUMAN) or r["Organism ID Interactor B"] != str(HUMAN):
                continue
            ids = []
            for side in ("A", "B"):
                gene_id = genes.get_or_create(HUMAN, r[f"Entrez Gene Interactor {side}"],
                                              r[f"Official Symbol Interactor {side}"])
                genes.add_id(gene_id, "SYSTEMATIC", r[f"Systematic Name Interactor {side}"])
                for acc in split_multi(r[f"SWISS-PROT Accessions Interactor {side}"]):
                    genes.add_id(gene_id, "UNIPROT", acc)
                for syn in split_multi(r[f"Synonyms Interactor {side}"]):
                    genes.add_synonym(gene_id, syn)
                ids.append(gene_id)

            pubmed_id = int(r["Publication Source"].split(":")[1])
            add_publication(pubmed_id, *parse_author(r["Author"]))

            biogrid_id = int(r["#BioGRID Interaction ID"])
            score = r["Score"]
            add_interaction(
                biogrid_id, ids[0], ids[1],
                type_id=sl_type,
                method_id=None,
                pubmed_id=pubmed_id,
                throughput=map_throughput(r["Throughput"]),
                score=None if score == "-" else score,
                qualifications=html.unescape(r["Qualifications"]) if r["Qualifications"] != "-" else None,
                source_db=r["Source Database"],
            )

            names = split_multi(r["Ontology Term Names"])
            for i, term in enumerate(split_multi(r["Ontology Term IDs"])):
                phenotypes.setdefault(term, names[i] if i < len(names) else None)
                interaction_phenotypes.add((biogrid_id, term))


# --------------------------------------------------------------------------
# 2. BioGRID MITAB (E. coli W3110, Ratte) – nur Interaktionen innerhalb der Art
# --------------------------------------------------------------------------

def mitab_gene(taxid, id_field, alt_field, alias_field):
    entrez = id_field.split(":", 1)[1]
    alts = alt_field.split("|")
    names = [a.split(":", 1)[1] for a in alts if a.startswith("entrez gene/locuslink:")]
    gene_id = genes.get_or_create(taxid, entrez, names[0] if names else None)
    if len(names) > 1:
        genes.add_id(gene_id, "SYSTEMATIC", names[1])
    for a in alts:
        if a.startswith("uniprot/swiss-prot:"):
            genes.add_id(gene_id, "UNIPROT", a.split(":", 1)[1])
    for a in split_multi(alias_field):
        m = re.match(r"entrez gene/locuslink:(.*)\(gene name synonym\)$", a)
        if m:
            genes.add_synonym(gene_id, m.group(1))
    return gene_id


def load_mitab(path, taxid):
    with open(path, newline="") as f:
        reader = csv.reader(f, delimiter="\t", quoting=csv.QUOTE_NONE)
        next(reader)
        for r in reader:
            if r[9] != f"taxid:{taxid}" or r[10] != f"taxid:{taxid}":
                continue
            gene_a = mitab_gene(taxid, r[0], r[2], r[4])
            gene_b = mitab_gene(taxid, r[1], r[3], r[5])

            pubmed_id = int(r[8].split(":")[1])
            add_publication(pubmed_id, *parse_author(r[7]))

            type_psi, type_name = parse_psi(r[11])
            method_psi, method_name = parse_psi(r[6])
            category = "genetic" if "genetic" in type_name or type_psi.startswith("MI:23") else "physical"

            score = r[14].split(":", 1)[1] if r[14].startswith("score:") else None
            if score == PLACEHOLDER_SCORE:
                score = None

            add_interaction(
                int(r[13].split(":")[1]), gene_a, gene_b,
                type_id=get_type(type_psi, type_name, category),
                method_id=get_method(method_psi, method_name),
                pubmed_id=pubmed_id,
                throughput=None,
                score=score,
                qualifications=None,
                source_db="BIOGRID",
            )


# --------------------------------------------------------------------------
# 3. Essentialität (nur humane Gene, Gene ID = Entrez)
# --------------------------------------------------------------------------

def load_essentiality():
    with open(ESSENTIAL_FILE, newline="") as f:
        reader = csv.reader(f, delimiter="\t")
        next(reader)
        for entrez, status, sources in reader:
            gene_id = genes.get_or_create(HUMAN, entrez)
            essentiality[gene_id] = 1 if status == "Essential" else 0
            for src in sources.split(","):
                pubmed_id = int(src.split(":")[1])
                add_publication(pubmed_id)
                essentiality_pubs.add((gene_id, pubmed_id))


# --------------------------------------------------------------------------
# 4. OMA-Orthologe (HUMAN -> RATNO / ECOBW)
# --------------------------------------------------------------------------

def is_entry_name(value):
    """UniProt-Entry-Name (z. B. DNAK_ECOLI) statt Accession (z. B. P0A6Y8)."""
    return "_" in value


def oma_gene(taxid, oma_id, uniprot, entrez, use_entrez=True):
    """Sucht das passende Gen: OMA-ID, Entrez, UniProt-Accession, Symbol aus Entry-Name."""
    gene_id = genes.find(taxid, "OMA", oma_id)
    if gene_id is None and use_entrez and entrez:
        gene_id = genes.find(taxid, "ENTREZ", entrez)
    if gene_id is None and uniprot and not is_entry_name(uniprot):
        gene_id = genes.find(taxid, "UNIPROT", uniprot)
    if gene_id is None and uniprot and is_entry_name(uniprot):
        gene_id = genes.find_symbol(taxid, uniprot.rsplit("_", 1)[0])
    if gene_id is None:
        gene_id = genes.create(taxid)
        if use_entrez:
            genes.add_id(gene_id, "ENTREZ", entrez)

    genes.add_id(gene_id, "OMA", oma_id)
    if uniprot:
        genes.add_id(gene_id, "UNIPROT_NAME" if is_entry_name(uniprot) else "UNIPROT", uniprot)
    return gene_id


def load_oma(path, taxid):
    # Entrez-IDs aus OMA (Stamm MG1655/BW2952) passen bei E. coli nicht zu W3110,
    # deshalb wird dort nur über UniProt bzw. Symbol verknüpft.
    use_entrez = taxid != ECOLI
    with open(path, newline="") as f:
        for r in csv.DictReader(f):
            human = oma_gene(HUMAN, r["OMAid_1"], r["UniProtKB/SwissProt_1"], r["EntrezGene_1"])
            other = oma_gene(taxid, r["OMAid_2"], r["UniProtKB/SwissProt_2"], r["EntrezGene_2"], use_entrez)
            group = int(r["OmaGroup"]) if r["OmaGroup"] else None
            if orthology.get((human, other)) is None:
                orthology[(human, other)] = group


# --------------------------------------------------------------------------
# Ausgabe
# --------------------------------------------------------------------------

def write(name, header, rows):
    rows = sorted(rows, key=lambda row: tuple((v is None, v) for v in row))
    with open(OUT / f"{name}.csv", "w", newline="") as f:
        w = csv.writer(f, quoting=csv.QUOTE_MINIMAL)
        w.writerow(header)
        for row in rows:
            w.writerow(["" if v is None else v for v in row])
    print(f"{name:<26}{len(rows):>9} Zeilen")


def main():
    load_sl()
    load_mitab(ECOLI_FILE, ECOLI)
    load_mitab(RAT_FILE, RAT)
    load_essentiality()
    load_oma(OMA_RAT_FILE, RAT)
    load_oma(OMA_ECOLI_FILE, ECOLI)

    OUT.mkdir(exist_ok=True)
    print("Geschrieben nach", OUT)
    write("organism", ["TAXID", "NAME", "OMA_CODE"], ORGANISMS)
    write("gene", ["GENE_ID", "TAXID", "SYMBOL"],
          [(gid, t, s) for gid, (t, s) in genes.genes.items()])
    write("gene_identifier", ["GENE_ID", "ID_TYPE", "ID_VALUE"], genes.identifiers)
    write("gene_synonym", ["GENE_ID", "SYNONYM_NAME"], genes.synonyms)
    write("publication", ["PUBMED_ID", "FIRST_AUTHOR", "YEAR"],
          [(p, a, y) for p, (a, y) in publications.items()])
    write("essentiality", ["GENE_ID", "IS_ESSENTIAL"], essentiality.items())
    write("essentiality_publication", ["GENE_ID", "PUBMED_ID"], essentiality_pubs)
    write("interaction_type", ["TYPE_ID", "PSI_MI_ID", "NAME", "CATEGORY", "SEVERITY"],
          [(tid, psi, n, c, s) for psi, (tid, n, c, s) in types.items()])
    write("detection_method", ["METHOD_ID", "PSI_MI_ID", "NAME"],
          [(mid, psi, n) for psi, (mid, n) in methods.items()])
    write("phenotype", ["ONTOLOGY_ID", "NAME"], phenotypes.items())
    cols = ["interaction_id", "gene_a_id", "gene_b_id", "type_id", "method_id", "pubmed_id",
            "throughput", "score", "qualifications", "source_db"]
    write("interaction", [c.upper() for c in cols], [tuple(i[c] for c in cols) for i in interactions])
    write("interaction_phenotype", ["INTERACTION_ID", "ONTOLOGY_ID"], interaction_phenotypes)
    write("orthology", ["HUMAN_GENE_ID", "ORTHOLOG_GENE_ID", "OMA_GROUP"],
          [(h, o, g) for (h, o), g in orthology.items()])


if __name__ == "__main__":
    main()
