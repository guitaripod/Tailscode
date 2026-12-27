"""The fifteen languages the store page is written in, and how a simulator is made to speak each of them."""

import typing


class Language(typing.NamedTuple):
    """What the app is launched with, what the whole simulator is set to, and iOS's own word on the button that lets
    an app put cards on the Lock Screen.

    Korean and Traditional Chinese take a clock of 24 hours: under their own iOS does not read the time the status bar is
    told.
    """

    language: str
    region: str
    system: str
    allow: str


LANGUAGES = {
    "en-US": Language("en", "en_US", "en_US", "Allow"),
    "da": Language("da", "da_DK", "da_DK", "Tillad"),
    "de-DE": Language("de", "de_DE", "de_DE", "Erlauben"),
    "es-ES": Language("es", "es_ES", "es_ES", "Permitir"),
    "fi": Language("fi", "fi_FI", "fi_FI", "Salli"),
    "fr-FR": Language("fr", "fr_FR", "fr_FR", "Autoriser"),
    "it": Language("it", "it_IT", "it_IT", "Consenti"),
    "ja": Language("ja", "ja_JP", "ja_JP", "許可"),
    "ko": Language("ko", "ko_KR", "ko_KR@hours=h23", "허용"),
    "no": Language("nb", "nb_NO", "nb_NO", "Tillat"),
    "pl": Language("pl", "pl_PL", "pl_PL", "Pozwalaj"),
    "pt-BR": Language("pt-BR", "pt_BR", "pt_BR", "Permitir"),
    "sv": Language("sv", "sv_SE", "sv_SE", "Tillåt"),
    "zh-Hans": Language("zh-Hans", "zh_CN", "zh_CN", "允许"),
    "zh-Hant": Language("zh-Hant", "zh_TW", "zh_TW@hours=h23", "允許"),
}

COPIES = {"en-GB": "en-US", "en-AU": "en-US", "es-MX": "es-ES"}
