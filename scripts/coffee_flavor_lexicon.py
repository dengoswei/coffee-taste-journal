"""Reviewed flavor aliases that augment the legacy Coffee Journal lexicon.

This module is deliberately data-only at runtime. Network discovery belongs in
``crawl_flavor_lexicon_candidates.py``; only explicitly reviewed concepts below
can enter the bundled profile and affect Fit or Novelty.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Iterable, Mapping, Sequence
import unicodedata


SOURCE_CATALOG = {
    "agrovoc": {
        "name": "FAO AGROVOC",
        "url": "https://www.fao.org/agrovoc/",
        "license": "CC-BY IGO 3.0",
        "role": "multilingual concept labels and agricultural hierarchy",
    },
    "taiwan_moa_kiwi": {
        "name": "Taiwan Ministry of Agriculture - Kiwifruit",
        "url": "https://kmweb.moa.gov.tw/knowledge_view.php?id=1906",
        "license": "official terminology reference",
        "role": "regional Chinese alias for kiwifruit",
    },
}


@dataclass(frozen=True)
class CuratedFlavorConcept:
    agrovoc_id: str
    family: str
    aliases: tuple[str, ...]
    source_ids: tuple[str, ...] = ("agrovoc",)
    collection: str = "fruit"

    @property
    def uri(self) -> str:
        identifier = self.agrovoc_id
        if not identifier.startswith("c_"):
            identifier = f"c_{identifier}"
        return f"http://aims.fao.org/aos/agrovoc/{identifier}"


@dataclass(frozen=True)
class ReviewedFlavorAliasSet:
    """Seller-note aliases admitted only after local evidence review."""

    family: str
    aliases: tuple[str, ...]
    provenance: str
    rationale: str


# The mapping is sensory, not botanical. For example, dates stay in the
# existing dried-fruit family even though AGROVOC places the crop under stone
# fruits. Concepts with no honest mapping to an existing scorer family remain
# absent and therefore deferred by the crawler report.
CURATED_FLAVOR_CONCEPTS: tuple[CuratedFlavorConcept, ...] = (
    # Berries and soft fruits.
    CuratedFlavorConcept("aeec9b59", "fruit.berry", ("bilberry", "bilberries", "whortleberry", "whortleberries", "欧洲越桔")),
    CuratedFlavorConcept("945", "fruit.berry", ("black currant", "black currants", "blackcurrant", "blackcurrants", "黑加仑", "黑茶藨子")),
    CuratedFlavorConcept("8e2fec74", "fruit.berry", ("bog blueberry", "bog blueberries", "沼泽蓝莓")),
    CuratedFlavorConcept("3b22c756", "fruit.berry", ("cape gooseberry", "cape gooseberries", "physalis", "食用酸浆")),
    CuratedFlavorConcept("526caa65", "fruit.berry", ("crowberry", "crowberries", "岩高兰")),
    CuratedFlavorConcept("7d974be2", "fruit.berry", ("currant", "currants", "加仑子")),
    CuratedFlavorConcept("2232", "fruit.berry", ("dewberry", "dewberries")),
    CuratedFlavorConcept("caacd4d4", "fruit.berry", ("goji berry", "goji berries", "wolfberry", "wolfberries", "枸杞", "枸杞子")),
    CuratedFlavorConcept("3333", "fruit.berry", ("gooseberry", "gooseberries", "茶藨子", "醋栗")),
    CuratedFlavorConcept("ebfdf3a4", "fruit.berry", ("lingonberry", "lingonberries", "cowberry", "cowberries", "红豆越桔")),
    CuratedFlavorConcept("8055f171", "fruit.berry", ("loganberry", "loganberries", "木果悬钩子")),
    CuratedFlavorConcept("60480662", "fruit.berry", ("rabbiteye blueberry", "rabbiteye blueberries", "兔眼蓝莓", "兔眼越桔")),
    CuratedFlavorConcept("6458", "fruit.berry", ("raspberry", "raspberries", "red raspberry", "red raspberries", "树莓")),
    CuratedFlavorConcept("bfa826ad", "fruit.berry", ("sea buckthorn", "sea-buckthorn", "sea buckthorn berry", "sea-buckthorn berries", "鼠李莓")),
    CuratedFlavorConcept("9767", "fruit.stone", ("sour cherry", "sour cherries", "酸樱桃")),
    CuratedFlavorConcept("9769", "fruit.stone", ("sweet cherry", "sweet cherries", "甜樱桃")),
    CuratedFlavorConcept("545", "fruit.stone", ("apricot", "apricots", "杏", "杏子")),
    CuratedFlavorConcept("5638", "fruit.stone", ("peach", "peaches", "yellow peach", "white peach", "桃", "桃子", "黄桃", "白桃")),
    CuratedFlavorConcept("6028", "fruit.stone", ("plum", "plums", "damson", "damsons", "greengage", "greengages", "李", "李子", "西洋李子", "青梅")),
    CuratedFlavorConcept("c2d57e35", "fruit.stone", ("sloe", "sloes", "blackthorn fruit", "黑刺李果")),
    CuratedFlavorConcept("50142", "fruit.berry", ("rose hip", "rose hips", "rosehip", "rosehips", "蔷薇果")),

    # Citrus.
    CuratedFlavorConcept("9233", "fruit.citrus", ("bergamot orange", "香柠檬")),
    CuratedFlavorConcept("15497", "fruit.citrus", ("calamondin", "calamondins", "calamansi", "kalamansi", "musk lime", "musk limes", "四季橘")),
    CuratedFlavorConcept("66133b33", "fruit.citrus", ("chinotto", "myrtle-leaf orange", "奇诺托橙")),
    CuratedFlavorConcept("1629", "fruit.citrus", ("citrange", "citranges", "枳橙")),
    CuratedFlavorConcept("1632", "fruit.citrus", ("citron", "citrons", "香橼")),
    CuratedFlavorConcept("9895", "fruit.citrus", ("clementine", "clementines", "克莱门氏小柑桔")),
    CuratedFlavorConcept("3358", "fruit.citrus", ("grapefruit", "grapefruits", "葡萄柚", "西柚")),
    CuratedFlavorConcept("22df2056", "fruit.citrus", ("kumquat", "kumquats", "金橘", "金桔")),
    CuratedFlavorConcept("4340", "fruit.citrus", ("limequat", "limequats", "莱姆金桔")),
    CuratedFlavorConcept("5375", "fruit.citrus", ("orangequat", "orangequats", "橙金桔")),
    CuratedFlavorConcept("6819", "fruit.citrus", ("satsuma", "satsumas", "温州蜜桔")),
    CuratedFlavorConcept("7006", "fruit.citrus", ("seville orange", "seville oranges", "sour orange", "sour oranges", "酸橙")),
    CuratedFlavorConcept("7550", "fruit.citrus", ("sweet orange", "sweet oranges", "blood orange", "blood oranges", "orange", "oranges", "甜橙", "血橙", "橙", "橙子")),
    CuratedFlavorConcept("7600", "fruit.citrus", ("tangelo", "tangelos", "ugli", "uglis", "橘柚", "桔柚")),
    CuratedFlavorConcept("7601", "fruit.citrus", ("tangerine", "tangerines", "蜜橘", "橘", "橘子")),
    CuratedFlavorConcept("7602", "fruit.citrus", ("tangor", "tangors", "桔橙")),

    # Pome, grape, melon, and dried-fruit expressions.
    CuratedFlavorConcept("13714", "fruit.pome", ("quince", "quinces", "榅桲")),
    CuratedFlavorConcept("2215", "fruit.grape", ("dessert grape", "dessert grapes", "甜食葡萄")),
    CuratedFlavorConcept("acbdb4b0", "fruit.grape", ("table grape", "table grapes", "鲜葡萄")),
    CuratedFlavorConcept("8403", "fruit.grape", ("wine grape", "wine grapes", "酿酒葡萄")),
    CuratedFlavorConcept("12714", "fruit.melon", ("cantaloupe", "cantaloupes", "香瓜")),
    CuratedFlavorConcept("12487", "fruit.melon", ("muskmelon", "muskmelons", "糙皮甜瓜")),
    CuratedFlavorConcept("acf09bff", "fruit.melon", ("honeydew melon", "honeydew melons", "冬甜瓜")),
    CuratedFlavorConcept("25475", "fruit.dried", ("date", "dates", "棕枣")),

    # Common tropical and subtropical flavor-note nouns.
    CuratedFlavorConcept("8697", "fruit.tropical", ("ackee", "ackees", "achee", "akee apple", "阿开木")),
    CuratedFlavorConcept("806", "fruit.tropical", ("banana", "bananas", "香蕉")),
    CuratedFlavorConcept("1f256793", "fruit.tropical", ("breadfruit", "breadfruits", "面包果")),
    CuratedFlavorConcept("ba7fc495", "fruit.tropical", ("cactus pear", "cactus pears", "prickly pear", "prickly pears", "仙人掌果")),
    CuratedFlavorConcept("9605", "fruit.tropical", ("carambola", "carambolas", "star fruit", "starfruit", "五敛子", "洋桃", "杨桃")),
    CuratedFlavorConcept("9761", "fruit.tropical", ("cherimoya", "cherimoyas", "南美番荔枝")),
    CuratedFlavorConcept("42ce209e", "fruit.tropical", ("dragon fruit", "dragon fruits", "pitaya", "pitahaya", "strawberry pear", "火龙果")),
    CuratedFlavorConcept("10488", "fruit.tropical", ("durian", "durians", "榴莲", "榴莲果")),
    CuratedFlavorConcept("11864", "fruit.tropical", ("jackfruit", "jackfruits", "jakfruit", "菠萝蜜")),
    CuratedFlavorConcept("12002", "fruit.tropical", ("kiwi", "kiwi fruit", "kiwifruit", "kiwifruits", "chinese gooseberry", "猕猴桃", "獼猴桃", "奇异果", "奇異果"), ("agrovoc", "taiwan_moa_kiwi")),
    CuratedFlavorConcept("331528", "fruit.tropical", ("longan", "longans", "longanberry", "longanberries", "dragon's eye", "龙眼")),
    CuratedFlavorConcept("4456", "fruit.tropical", ("lucuma", "lucumas", "蛋黄果")),
    CuratedFlavorConcept("12368", "fruit.tropical", ("mangosteen", "mangosteens", "山竹", "倒捻子")),
    CuratedFlavorConcept("13087", "fruit.tropical", ("papaya", "papayas", "番木瓜")),
    CuratedFlavorConcept("13127", "fruit.tropical", ("passion fruit", "passion fruits", "passionfruit", "鸡蛋果", "西番莲果")),
    CuratedFlavorConcept("ceb1a952", "fruit.tropical", ("pawpaw", "pawpaws", "papaw", "泡泡果")),
    CuratedFlavorConcept("13754", "fruit.tropical", ("rambutan", "rambutans", "红毛丹")),
    # Non-fruit terms can use the same reviewed provenance model without being
    # required to appear in the fruit-crawl response.
    CuratedFlavorConcept(
        "41d978c7",
        "spice_herbal",
        ("lemon grass", "lemongrass", "柠檬草", "香茅"),
        collection="other",
    ),
)


# These aliases come from reviewed coffee seller cards rather than an ontology.
# Keeping them separate avoids attributing seller wording or source typos to
# AGROVOC while still making the bundled scoring decision auditable.
REVIEWED_SELLER_ALIAS_SETS: tuple[ReviewedFlavorAliasSet, ...] = (
    ReviewedFlavorAliasSet(
        "fruit.citrus",
        ("candied orange peel", "蜜饯橙皮"),
        "reviewed_discover_seller_cards_2026-09-18",
        "Candied orange peel is an explicit citrus-peel flavor note.",
    ),
    ReviewedFlavorAliasSet(
        "fruit.stone",
        ("ripe stone fruit", "成熟核果", "stone fruits", "核果", "核果类"),
        "reviewed_discover_seller_cards_2026-09-18",
        "Generic ripe stone-fruit wording maps directly to the existing stone-fruit family.",
    ),
    ReviewedFlavorAliasSet(
        "floral",
        ("heather", "broom heather", "帚石楠"),
        "reviewed_discover_seller_cards_2026-09-18",
        "Heather is used here as a seller-declared floral aroma.",
    ),
    ReviewedFlavorAliasSet(
        "fruit.berry",
        ("marionberry", "marionberries", "马里恩莓"),
        "reviewed_discover_seller_cards_2026-09-18",
        "Marionberry is a blackberry cultivar and belongs to the berry family.",
    ),
    ReviewedFlavorAliasSet(
        "fruit.berry",
        ("red berry", "red berries", "红莓"),
        "reviewed_discover_seller_cards_2026-09-18",
        "Generic red-berry seller wording belongs to the berry family.",
    ),
    ReviewedFlavorAliasSet(
        "tea",
        ("sencha", "煎茶"),
        "reviewed_discover_seller_cards_2026-09-18",
        "Sencha is a green-tea expression and belongs to the existing tea family.",
    ),
    ReviewedFlavorAliasSet(
        "fruit.stone",
        ("水蜜桃", "水蜜桃莉"),
        "reviewed_discover_seller_cards_2026-09-18",
        "The exact seller-card typo 水蜜桃莉 is backed by the same card's French Pêche label.",
    ),
    ReviewedFlavorAliasSet(
        "spice_herbal",
        ("ginger", "姜", "生姜", "黄姜", "甜黄姜"),
        "reviewed_discover_seller_cards_2026-10-31",
        "Ginger is a culinary spice; 姜 alone stays whole-descriptor only under the one-character CJK rule.",
    ),
    ReviewedFlavorAliasSet(
        "floral",
        ("lilac", "丁香花", "紫丁香"),
        "reviewed_discover_seller_cards_2026-10-31",
        "Lilac is a flower. Bare 丁香 stays unmapped because it also names clove, a spice.",
    ),
    ReviewedFlavorAliasSet(
        "fruit.stone",
        ("杏儿",),
        "reviewed_discover_seller_cards_2026-10-31",
        "杏儿 is a regional name for apricot and cannot match inside 杏仁.",
    ),
)


@dataclass(frozen=True)
class ReviewedFlavorTranslation:
    """Whole-note translation onto one existing Chinese or English lexicon term."""

    source: str
    canonical: str
    provenance: str
    rationale: str


# Notes whose script is Latin but whose language is neither the lexicon's English
# nor Chinese. Matching and display use the canonical term. The stored extraction
# keeps the original spelling. Whole note only: a longer sentence is not rewritten.
REVIEWED_FLAVOR_TRANSLATIONS: tuple[ReviewedFlavorTranslation, ...] = (
    ReviewedFlavorTranslation(
        "flor de azahar",
        "orange blossom",
        "reviewed_discover_seller_cards_2026-10-31",
        "Spanish for orange blossom on the NOMAD F.CO.FAJI bag. The English term is already floral.",
    ),
    ReviewedFlavorTranslation(
        "fresa",
        "strawberry",
        "reviewed_discover_seller_cards_2026-10-31",
        "Spanish for strawberry.",
    ),
    ReviewedFlavorTranslation(
        "fresas",
        "strawberry",
        "reviewed_discover_seller_cards_2026-10-31",
        "Spanish plural of strawberry.",
    ),
    ReviewedFlavorTranslation(
        "fresa confitada",
        "strawberry",
        "reviewed_discover_seller_cards_2026-10-31",
        "Candied strawberry. The fruit term is strawberry; the preparation does not add another family.",
    ),
)


def flavor_translation_index(
    translations: Sequence[ReviewedFlavorTranslation] = REVIEWED_FLAVOR_TRANSLATIONS,
) -> dict[str, str]:
    index: dict[str, str] = {}
    for item in translations:
        if not item.source or not item.canonical or not item.provenance or not item.rationale:
            raise ValueError("incomplete reviewed flavor translation")
        key = normalized_alias(item.source)
        if not key or key in index:
            raise ValueError(f"duplicate flavor translation: {item.source}")
        if normalized_alias(item.canonical) == key:
            raise ValueError(f"flavor translation is a no-op: {item.source}")
        index[key] = item.canonical
    return index


def translate_flavor_note(
    value: str,
    translations: Sequence[ReviewedFlavorTranslation] = REVIEWED_FLAVOR_TRANSLATIONS,
) -> str:
    """Return the Chinese or English lexicon term for a whole foreign note."""
    key = normalized_alias(str(value or ""))
    return flavor_translation_index(translations).get(key, str(value or ""))


def validate_flavor_translations(
    vocabulary: Mapping[str, Iterable[str]],
    translations: Sequence[ReviewedFlavorTranslation] = REVIEWED_FLAVOR_TRANSLATIONS,
) -> None:
    index = flavor_translation_index(translations)
    known = {
        normalized_alias(term)
        for terms in vocabulary.values()
        for term in terms
    }
    missing = sorted(canonical for canonical in index.values() if normalized_alias(canonical) not in known)
    if missing:
        raise ValueError(f"flavor translations target unknown lexicon terms: {missing}")


# Reviewed concept-level coverage, including regional names, traditional forms,
# and English plurals. Never infer a sensory family from botanical membership
# (wampee is in Rutaceae but is not a citrus flavor), or from a single CJK glyph.
# Provenance identifies terminology evidence; family assignment is our explicit
# sensory policy. This list is checked against an independent market corpus at
# export, and the same corpus exercises the bundled Swift scorer.
REVIEWED_MARKET_ALIAS_SETS: tuple[ReviewedFlavorAliasSet, ...] = (
    ReviewedFlavorAliasSet("floral", ("white flower", "white flowers", "白色花", "白花"),
        "reviewed_seller_cards_2026-10-18", "Explicit white-flower seller aromas belong to floral."),
    ReviewedFlavorAliasSet("fruit.tropical", ("pineapple", "pineapples", "菠萝", "菠蘿", "凤梨", "鳳梨"),
        "https://kmweb.moa.gov.tw/subject/subject.php?id=5906", "Regional names for the same pineapple concept."),
    ReviewedFlavorAliasSet("fruit.citrus", ("pomelo", "pomelos", "pummelo", "pummelos", "文旦", "文旦柚", "柚子"),
        "https://fae.moa.gov.tw/map/food_item.php?id=48&type=AS01", "Wentan is a pomelo cultivar; citrus is the existing sensory family."),
    ReviewedFlavorAliasSet("fruit.stone", ("杏桃", "樱桃", "櫻桃", "车厘子", "車厘子", "cherry", "cherries", "黃桃"),
        "https://www.cfs.gov.hk/tc_chi/programme/programme_firm/files/2nd_HKTDS_Report_c.pdf; reviewed_seller_cards_2026-10-18", "Regional apricot and cherry names retain the existing stone-fruit family."),
    ReviewedFlavorAliasSet("tea", ("龙井", "龍井", "longjing", "dragon well tea", "烏龍茶", "紅茶", "綠茶"),
        "https://gjcr.moa.gov.cn/cjt/202005/t20200517_6344282.htm", "Longjing is green tea; traditional spellings retain the same tea family."),
    ReviewedFlavorAliasSet("fruit.tropical", ("罗望子", "羅望子", "酸角", "tamarind", "tamarinds"),
        "https://www.nmns.edu.tw/ch/exhibitions/galleries/botanical-garden/flowers/Flower-000022/", "Unqualified tamarind fruit wording uses the existing tropical sensory family."),
    ReviewedFlavorAliasSet("fruit.tropical", ("黄皮果", "黃皮果", "wampee", "wampi"),
        "https://scib.cas.cn/hx/202406/t20240620_7193457.html", "Wampee seller fruit wording is mapped to tropical, not botanical citrus."),
    ReviewedFlavorAliasSet("fruit.tropical", ("lychees", "litchi", "litchis", "西番蓮果"),
        "https://www.fao.org/agrovoc/; reviewed_market_language_2026-10-18", "Equivalent lychee labels and traditional passion-fruit spelling."),
    ReviewedFlavorAliasSet("fruit.berry", ("strawberries", "blueberries", "藍莓", "樹莓", "黑加侖"),
        "https://www.fao.org/agrovoc/; reviewed_market_language_2026-10-18", "Plural and traditional forms of existing berry concepts."),
    ReviewedFlavorAliasSet("fruit.citrus", ("檸檬", "lemons"),
        "reviewed_market_language_2026-10-18", "Traditional and plural labels for the existing lemon concept."),
    ReviewedFlavorAliasSet("fruit.citrus", ("橙肉",),
        "reviewed_seller_card_alpenglow_2026-11-07", "Orange flesh describes the existing orange fruit flavor."),
    ReviewedFlavorAliasSet("floral", ("桂花", "osmanthus", "橙花", "orange blossom", "orange blossoms"),
        "reviewed_market_language_2026-10-18", "Explicit flower phrases override shorter orange-fruit tokens."),
    ReviewedFlavorAliasSet("fruit.dried", ("葡萄乾", "raisins", "無花果"),
        "reviewed_market_language_2026-10-18", "Traditional and plural labels preserve dried-fruit semantics, including grape suppression."),
    ReviewedFlavorAliasSet("fruit.pome", ("蘋果",),
        "reviewed_market_language_2026-10-18", "Traditional apple spelling."),
    ReviewedFlavorAliasSet("spice_herbal", ("檸檬草", "無花果葉"),
        "reviewed_market_language_2026-10-18", "Whole herbal phrases override shorter fruit labels."),
    ReviewedFlavorAliasSet("fruit.stone", ("油桃",),
        "reviewed_seller_cards_2026-11-26", "Chinese for nectarine; single-character 桃 does not match inside 油桃."),
    ReviewedFlavorAliasSet("sweet.browning", ("太妃糖",),
        "reviewed_seller_cards_2026-11-26", "Chinese for toffee, matching existing English toffee entry."),
    ReviewedFlavorAliasSet("fruit.berry", ("云莓", "cloudberry", "cloudberries"),
        "reviewed_seller_cards_2026-11-26", "Cloudberry (Rubus chamaemorus) is a berry descriptor in Nordic/Kenyan lots."),
)


def normalized_alias(value: str) -> str:
    return " ".join(unicodedata.normalize("NFKC", value).casefold().split())


def validate_curated_concepts(
    concepts: Sequence[CuratedFlavorConcept] = CURATED_FLAVOR_CONCEPTS,
) -> None:
    seen_ids: set[str] = set()
    alias_families: dict[str, set[str]] = {}
    for concept in concepts:
        concept_id = concept.agrovoc_id.removeprefix("c_")
        if concept_id in seen_ids:
            raise ValueError(f"duplicate curated concept: {concept.agrovoc_id}")
        seen_ids.add(concept_id)
        if not concept.family or not concept.aliases:
            raise ValueError(f"incomplete curated concept: {concept.agrovoc_id}")
        unknown_sources = set(concept.source_ids) - set(SOURCE_CATALOG)
        if unknown_sources:
            raise ValueError(
                f"unknown source for {concept.agrovoc_id}: {sorted(unknown_sources)}"
            )
        for raw_alias in concept.aliases:
            alias = normalized_alias(raw_alias)
            if not alias:
                raise ValueError(f"empty alias for {concept.agrovoc_id}")
            alias_families.setdefault(alias, set()).add(concept.family)
    conflicts = {
        alias: sorted(families)
        for alias, families in alias_families.items()
        if len(families) > 1
    }
    if conflicts:
        raise ValueError(f"curated aliases map to conflicting families: {conflicts}")


def validate_reviewed_alias_sets(
    alias_sets: Sequence[ReviewedFlavorAliasSet] = REVIEWED_SELLER_ALIAS_SETS,
) -> None:
    alias_families: dict[str, set[str]] = {}
    for alias_set in alias_sets:
        if not alias_set.family or not alias_set.aliases:
            raise ValueError("incomplete reviewed seller alias set")
        if not alias_set.provenance or not alias_set.rationale:
            raise ValueError("reviewed seller aliases require provenance and rationale")
        for raw_alias in alias_set.aliases:
            alias = normalized_alias(raw_alias)
            if not alias:
                raise ValueError("empty reviewed seller alias")
            alias_families.setdefault(alias, set()).add(alias_set.family)
    conflicts = {
        alias: sorted(families)
        for alias, families in alias_families.items()
        if len(families) > 1
    }
    if conflicts:
        raise ValueError(
            f"reviewed seller aliases map to conflicting families: {conflicts}"
        )


def merge_category_terms(
    base: Mapping[str, Iterable[str]],
    concepts: Sequence[CuratedFlavorConcept] = CURATED_FLAVOR_CONCEPTS,
    reviewed_alias_sets: Sequence[ReviewedFlavorAliasSet] = REVIEWED_SELLER_ALIAS_SETS + REVIEWED_MARKET_ALIAS_SETS,
) -> dict[str, tuple[str, ...]]:
    """Return legacy terms plus reviewed aliases, preserving stable order."""
    validate_curated_concepts(concepts)
    validate_reviewed_alias_sets(reviewed_alias_sets)
    merged = {family: list(terms) for family, terms in base.items()}
    merged_aliases = {
        family: {normalized_alias(term) for term in terms}
        for family, terms in merged.items()
    }
    owners: dict[str, set[str]] = {}
    for family, terms in merged.items():
        for term in terms:
            owners.setdefault(normalized_alias(term), set()).add(family)

    additions = [
        (concept.family, concept.aliases, f"curated concept {concept.agrovoc_id}")
        for concept in concepts
    ] + [
        (alias_set.family, alias_set.aliases, "reviewed seller alias set")
        for alias_set in reviewed_alias_sets
    ]
    for family, aliases, label in additions:
        if family not in merged:
            raise ValueError(
                f"{label} uses unknown family {family}"
            )
        for raw_alias in aliases:
            alias = normalized_alias(raw_alias)
            existing = owners.get(alias, set())
            if existing and family not in existing:
                raise ValueError(
                    f"curated alias {raw_alias!r} conflicts with legacy families "
                    f"{sorted(existing)}"
                )
            if alias not in merged_aliases[family]:
                merged[family].append(raw_alias)
                merged_aliases[family].add(alias)
            owners.setdefault(alias, set()).add(family)
    return {family: tuple(terms) for family, terms in merged.items()}


def curated_concepts_by_uri(
    *, collection: str | None = None,
) -> dict[str, CuratedFlavorConcept]:
    validate_curated_concepts()
    return {
        concept.uri: concept
        for concept in CURATED_FLAVOR_CONCEPTS
        if collection is None or concept.collection == collection
    }
