#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t small__ai21_cast[] = {
#embed "small/ai21.cast"
};
static const _Alignas(16) uint8_t small__aionlabs_cast[] = {
#embed "small/aionLabs.cast"
};
static const _Alignas(16) uint8_t small__anthropic_cast[] = {
#embed "small/anthropic.cast"
};
static const _Alignas(16) uint8_t small__antigravity_cast[] = {
#embed "small/antigravity.cast"
};
static const _Alignas(16) uint8_t small__appleintelligence_cast[] = {
#embed "small/appleIntelligence.cast"
};
static const _Alignas(16) uint8_t small__baidu_cast[] = {
#embed "small/baidu.cast"
};
static const _Alignas(16) uint8_t small__bedrock_cast[] = {
#embed "small/bedrock.cast"
};
static const _Alignas(16) uint8_t small__bytedance_cast[] = {
#embed "small/byteDance.cast"
};
static const _Alignas(16) uint8_t small__cerebras_cast[] = {
#embed "small/cerebras.cast"
};
static const _Alignas(16) uint8_t small__claude_cast[] = {
#embed "small/claude.cast"
};
static const _Alignas(16) uint8_t small__claudecode_cast[] = {
#embed "small/claudeCode.cast"
};
static const _Alignas(16) uint8_t small__cloudflare_cast[] = {
#embed "small/cloudflare.cast"
};
static const _Alignas(16) uint8_t small__codex_cast[] = {
#embed "small/codex.cast"
};
static const _Alignas(16) uint8_t small__cohere_cast[] = {
#embed "small/cohere.cast"
};
static const _Alignas(16) uint8_t small__copilot_cast[] = {
#embed "small/copilot.cast"
};
static const _Alignas(16) uint8_t small__cursor_cast[] = {
#embed "small/cursor.cast"
};
static const _Alignas(16) uint8_t small__deepinfra_cast[] = {
#embed "small/deepInfra.cast"
};
static const _Alignas(16) uint8_t small__deepseek_cast[] = {
#embed "small/deepSeek.cast"
};
static const _Alignas(16) uint8_t small__ferncrane_cast[] = {
#embed "small/fernCrane.cast"
};
static const _Alignas(16) uint8_t small__ferndragon_cast[] = {
#embed "small/fernDragon.cast"
};
static const _Alignas(16) uint8_t small__fernhare_cast[] = {
#embed "small/fernHare.cast"
};
static const _Alignas(16) uint8_t small__fernkoi_cast[] = {
#embed "small/fernKoi.cast"
};
static const _Alignas(16) uint8_t small__fernowl_cast[] = {
#embed "small/fernOwl.cast"
};
static const _Alignas(16) uint8_t small__fernwolf_cast[] = {
#embed "small/fernWolf.cast"
};
static const _Alignas(16) uint8_t small__fireworks_cast[] = {
#embed "small/fireworks.cast"
};
static const _Alignas(16) uint8_t small__gemini_cast[] = {
#embed "small/gemini.cast"
};
static const _Alignas(16) uint8_t small__gemma_cast[] = {
#embed "small/gemma.cast"
};
static const _Alignas(16) uint8_t small__github_cast[] = {
#embed "small/github.cast"
};
static const _Alignas(16) uint8_t small__goose_cast[] = {
#embed "small/goose.cast"
};
static const _Alignas(16) uint8_t small__grok_cast[] = {
#embed "small/grok.cast"
};
static const _Alignas(16) uint8_t small__groq_cast[] = {
#embed "small/groq.cast"
};
static const _Alignas(16) uint8_t small__hermes_cast[] = {
#embed "small/hermes.cast"
};
static const _Alignas(16) uint8_t small__huggingface_cast[] = {
#embed "small/huggingFace.cast"
};
static const _Alignas(16) uint8_t small__hunyuan_cast[] = {
#embed "small/hunyuan.cast"
};
static const _Alignas(16) uint8_t small__ibm_cast[] = {
#embed "small/ibm.cast"
};
static const _Alignas(16) uint8_t small__inception_cast[] = {
#embed "small/inception.cast"
};
static const _Alignas(16) uint8_t small__indigocrane_cast[] = {
#embed "small/indigoCrane.cast"
};
static const _Alignas(16) uint8_t small__indigodragon_cast[] = {
#embed "small/indigoDragon.cast"
};
static const _Alignas(16) uint8_t small__indigohare_cast[] = {
#embed "small/indigoHare.cast"
};
static const _Alignas(16) uint8_t small__indigokoi_cast[] = {
#embed "small/indigoKoi.cast"
};
static const _Alignas(16) uint8_t small__indigoowl_cast[] = {
#embed "small/indigoOwl.cast"
};
static const _Alignas(16) uint8_t small__indigowolf_cast[] = {
#embed "small/indigoWolf.cast"
};
static const _Alignas(16) uint8_t small__ivorybishop_cast[] = {
#embed "small/ivoryBishop.cast"
};
static const _Alignas(16) uint8_t small__ivoryking_cast[] = {
#embed "small/ivoryKing.cast"
};
static const _Alignas(16) uint8_t small__ivoryknight_cast[] = {
#embed "small/ivoryKnight.cast"
};
static const _Alignas(16) uint8_t small__ivorypawn_cast[] = {
#embed "small/ivoryPawn.cast"
};
static const _Alignas(16) uint8_t small__ivoryqueen_cast[] = {
#embed "small/ivoryQueen.cast"
};
static const _Alignas(16) uint8_t small__ivoryrook_cast[] = {
#embed "small/ivoryRook.cast"
};
static const _Alignas(16) uint8_t small__jadebishop_cast[] = {
#embed "small/jadeBishop.cast"
};
static const _Alignas(16) uint8_t small__jadeking_cast[] = {
#embed "small/jadeKing.cast"
};
static const _Alignas(16) uint8_t small__jadeknight_cast[] = {
#embed "small/jadeKnight.cast"
};
static const _Alignas(16) uint8_t small__jadepawn_cast[] = {
#embed "small/jadePawn.cast"
};
static const _Alignas(16) uint8_t small__jadequeen_cast[] = {
#embed "small/jadeQueen.cast"
};
static const _Alignas(16) uint8_t small__jaderook_cast[] = {
#embed "small/jadeRook.cast"
};
static const _Alignas(16) uint8_t small__kimi_cast[] = {
#embed "small/kimi.cast"
};
static const _Alignas(16) uint8_t small__kiro_cast[] = {
#embed "small/kiro.cast"
};
static const _Alignas(16) uint8_t small__ling_cast[] = {
#embed "small/ling.cast"
};
static const _Alignas(16) uint8_t small__liquid_cast[] = {
#embed "small/liquid.cast"
};
static const _Alignas(16) uint8_t small__meta_cast[] = {
#embed "small/meta.cast"
};
static const _Alignas(16) uint8_t small__microsoft_cast[] = {
#embed "small/microsoft.cast"
};
static const _Alignas(16) uint8_t small__minimax_cast[] = {
#embed "small/miniMax.cast"
};
static const _Alignas(16) uint8_t small__mistral_cast[] = {
#embed "small/mistral.cast"
};
static const _Alignas(16) uint8_t small__moonshot_cast[] = {
#embed "small/moonshot.cast"
};
static const _Alignas(16) uint8_t small__morph_cast[] = {
#embed "small/morph.cast"
};
static const _Alignas(16) uint8_t small__nebius_cast[] = {
#embed "small/nebius.cast"
};
static const _Alignas(16) uint8_t small__nous_cast[] = {
#embed "small/nous.cast"
};
static const _Alignas(16) uint8_t small__nova_cast[] = {
#embed "small/nova.cast"
};
static const _Alignas(16) uint8_t small__novita_cast[] = {
#embed "small/novita.cast"
};
static const _Alignas(16) uint8_t small__nvidia_cast[] = {
#embed "small/nvidia.cast"
};
static const _Alignas(16) uint8_t small__ohmypi_cast[] = {
#embed "small/ohMyPi.cast"
};
static const _Alignas(16) uint8_t small__ollama_cast[] = {
#embed "small/ollama.cast"
};
static const _Alignas(16) uint8_t small__onyxbishop_cast[] = {
#embed "small/onyxBishop.cast"
};
static const _Alignas(16) uint8_t small__onyxking_cast[] = {
#embed "small/onyxKing.cast"
};
static const _Alignas(16) uint8_t small__onyxknight_cast[] = {
#embed "small/onyxKnight.cast"
};
static const _Alignas(16) uint8_t small__onyxpawn_cast[] = {
#embed "small/onyxPawn.cast"
};
static const _Alignas(16) uint8_t small__onyxqueen_cast[] = {
#embed "small/onyxQueen.cast"
};
static const _Alignas(16) uint8_t small__onyxrook_cast[] = {
#embed "small/onyxRook.cast"
};
static const _Alignas(16) uint8_t small__openai_cast[] = {
#embed "small/openAI.cast"
};
static const _Alignas(16) uint8_t small__opencode_cast[] = {
#embed "small/openCode.cast"
};
static const _Alignas(16) uint8_t small__openrouter_cast[] = {
#embed "small/openRouter.cast"
};
static const _Alignas(16) uint8_t small__perceptron_cast[] = {
#embed "small/perceptron.cast"
};
static const _Alignas(16) uint8_t small__perplexity_cast[] = {
#embed "small/perplexity.cast"
};
static const _Alignas(16) uint8_t small__qwen_cast[] = {
#embed "small/qwen.cast"
};
static const _Alignas(16) uint8_t small__reflection_cast[] = {
#embed "small/reflection.cast"
};
static const _Alignas(16) uint8_t small__reka_cast[] = {
#embed "small/reka.cast"
};
static const _Alignas(16) uint8_t small__relace_cast[] = {
#embed "small/relace.cast"
};
static const _Alignas(16) uint8_t small__rosecrane_cast[] = {
#embed "small/roseCrane.cast"
};
static const _Alignas(16) uint8_t small__rosedragon_cast[] = {
#embed "small/roseDragon.cast"
};
static const _Alignas(16) uint8_t small__rosehare_cast[] = {
#embed "small/roseHare.cast"
};
static const _Alignas(16) uint8_t small__rosekoi_cast[] = {
#embed "small/roseKoi.cast"
};
static const _Alignas(16) uint8_t small__roseowl_cast[] = {
#embed "small/roseOwl.cast"
};
static const _Alignas(16) uint8_t small__rosewolf_cast[] = {
#embed "small/roseWolf.cast"
};
static const _Alignas(16) uint8_t small__rubybishop_cast[] = {
#embed "small/rubyBishop.cast"
};
static const _Alignas(16) uint8_t small__rubyking_cast[] = {
#embed "small/rubyKing.cast"
};
static const _Alignas(16) uint8_t small__rubyknight_cast[] = {
#embed "small/rubyKnight.cast"
};
static const _Alignas(16) uint8_t small__rubypawn_cast[] = {
#embed "small/rubyPawn.cast"
};
static const _Alignas(16) uint8_t small__rubyqueen_cast[] = {
#embed "small/rubyQueen.cast"
};
static const _Alignas(16) uint8_t small__rubyrook_cast[] = {
#embed "small/rubyRook.cast"
};
static const _Alignas(16) uint8_t small__sakana_cast[] = {
#embed "small/sakana.cast"
};
static const _Alignas(16) uint8_t small__snowcrane_cast[] = {
#embed "small/snowCrane.cast"
};
static const _Alignas(16) uint8_t small__snowdragon_cast[] = {
#embed "small/snowDragon.cast"
};
static const _Alignas(16) uint8_t small__snowhare_cast[] = {
#embed "small/snowHare.cast"
};
static const _Alignas(16) uint8_t small__snowkoi_cast[] = {
#embed "small/snowKoi.cast"
};
static const _Alignas(16) uint8_t small__snowowl_cast[] = {
#embed "small/snowOwl.cast"
};
static const _Alignas(16) uint8_t small__snowwolf_cast[] = {
#embed "small/snowWolf.cast"
};
static const _Alignas(16) uint8_t small__starblackbishop_cast[] = {
#embed "small/starBlackBishop.cast"
};
static const _Alignas(16) uint8_t small__starblackking_cast[] = {
#embed "small/starBlackKing.cast"
};
static const _Alignas(16) uint8_t small__starblackknight_cast[] = {
#embed "small/starBlackKnight.cast"
};
static const _Alignas(16) uint8_t small__starblackpawn_cast[] = {
#embed "small/starBlackPawn.cast"
};
static const _Alignas(16) uint8_t small__starblackqueen_cast[] = {
#embed "small/starBlackQueen.cast"
};
static const _Alignas(16) uint8_t small__starblackrook_cast[] = {
#embed "small/starBlackRook.cast"
};
static const _Alignas(16) uint8_t small__stargreenbishop_cast[] = {
#embed "small/starGreenBishop.cast"
};
static const _Alignas(16) uint8_t small__stargreenking_cast[] = {
#embed "small/starGreenKing.cast"
};
static const _Alignas(16) uint8_t small__stargreenknight_cast[] = {
#embed "small/starGreenKnight.cast"
};
static const _Alignas(16) uint8_t small__stargreenpawn_cast[] = {
#embed "small/starGreenPawn.cast"
};
static const _Alignas(16) uint8_t small__stargreenqueen_cast[] = {
#embed "small/starGreenQueen.cast"
};
static const _Alignas(16) uint8_t small__stargreenrook_cast[] = {
#embed "small/starGreenRook.cast"
};
static const _Alignas(16) uint8_t small__starredbishop_cast[] = {
#embed "small/starRedBishop.cast"
};
static const _Alignas(16) uint8_t small__starredking_cast[] = {
#embed "small/starRedKing.cast"
};
static const _Alignas(16) uint8_t small__starredknight_cast[] = {
#embed "small/starRedKnight.cast"
};
static const _Alignas(16) uint8_t small__starredpawn_cast[] = {
#embed "small/starRedPawn.cast"
};
static const _Alignas(16) uint8_t small__starredqueen_cast[] = {
#embed "small/starRedQueen.cast"
};
static const _Alignas(16) uint8_t small__starredrook_cast[] = {
#embed "small/starRedRook.cast"
};
static const _Alignas(16) uint8_t small__starwhitebishop_cast[] = {
#embed "small/starWhiteBishop.cast"
};
static const _Alignas(16) uint8_t small__starwhiteking_cast[] = {
#embed "small/starWhiteKing.cast"
};
static const _Alignas(16) uint8_t small__starwhiteknight_cast[] = {
#embed "small/starWhiteKnight.cast"
};
static const _Alignas(16) uint8_t small__starwhitepawn_cast[] = {
#embed "small/starWhitePawn.cast"
};
static const _Alignas(16) uint8_t small__starwhitequeen_cast[] = {
#embed "small/starWhiteQueen.cast"
};
static const _Alignas(16) uint8_t small__starwhiterook_cast[] = {
#embed "small/starWhiteRook.cast"
};
static const _Alignas(16) uint8_t small__stepfun_cast[] = {
#embed "small/stepFun.cast"
};
static const _Alignas(16) uint8_t small__together_cast[] = {
#embed "small/together.cast"
};
static const _Alignas(16) uint8_t small__upstage_cast[] = {
#embed "small/upstage.cast"
};
static const _Alignas(16) uint8_t small__vercel_cast[] = {
#embed "small/vercel.cast"
};
static const _Alignas(16) uint8_t small__vertexai_cast[] = {
#embed "small/vertexAI.cast"
};
static const _Alignas(16) uint8_t small__xai_cast[] = {
#embed "small/xAI.cast"
};
static const _Alignas(16) uint8_t small__xiaomi_cast[] = {
#embed "small/xiaomi.cast"
};
static const _Alignas(16) uint8_t small__zai_cast[] = {
#embed "small/zai.cast"
};

static const TSCastFile files[] = {
    {"small/ai21.cast", small__ai21_cast, sizeof small__ai21_cast},
    {"small/aionLabs.cast", small__aionlabs_cast, sizeof small__aionlabs_cast},
    {"small/anthropic.cast", small__anthropic_cast, sizeof small__anthropic_cast},
    {"small/antigravity.cast", small__antigravity_cast, sizeof small__antigravity_cast},
    {"small/appleIntelligence.cast", small__appleintelligence_cast, sizeof small__appleintelligence_cast},
    {"small/baidu.cast", small__baidu_cast, sizeof small__baidu_cast},
    {"small/bedrock.cast", small__bedrock_cast, sizeof small__bedrock_cast},
    {"small/byteDance.cast", small__bytedance_cast, sizeof small__bytedance_cast},
    {"small/cerebras.cast", small__cerebras_cast, sizeof small__cerebras_cast},
    {"small/claude.cast", small__claude_cast, sizeof small__claude_cast},
    {"small/claudeCode.cast", small__claudecode_cast, sizeof small__claudecode_cast},
    {"small/cloudflare.cast", small__cloudflare_cast, sizeof small__cloudflare_cast},
    {"small/codex.cast", small__codex_cast, sizeof small__codex_cast},
    {"small/cohere.cast", small__cohere_cast, sizeof small__cohere_cast},
    {"small/copilot.cast", small__copilot_cast, sizeof small__copilot_cast},
    {"small/cursor.cast", small__cursor_cast, sizeof small__cursor_cast},
    {"small/deepInfra.cast", small__deepinfra_cast, sizeof small__deepinfra_cast},
    {"small/deepSeek.cast", small__deepseek_cast, sizeof small__deepseek_cast},
    {"small/fernCrane.cast", small__ferncrane_cast, sizeof small__ferncrane_cast},
    {"small/fernDragon.cast", small__ferndragon_cast, sizeof small__ferndragon_cast},
    {"small/fernHare.cast", small__fernhare_cast, sizeof small__fernhare_cast},
    {"small/fernKoi.cast", small__fernkoi_cast, sizeof small__fernkoi_cast},
    {"small/fernOwl.cast", small__fernowl_cast, sizeof small__fernowl_cast},
    {"small/fernWolf.cast", small__fernwolf_cast, sizeof small__fernwolf_cast},
    {"small/fireworks.cast", small__fireworks_cast, sizeof small__fireworks_cast},
    {"small/gemini.cast", small__gemini_cast, sizeof small__gemini_cast},
    {"small/gemma.cast", small__gemma_cast, sizeof small__gemma_cast},
    {"small/github.cast", small__github_cast, sizeof small__github_cast},
    {"small/goose.cast", small__goose_cast, sizeof small__goose_cast},
    {"small/grok.cast", small__grok_cast, sizeof small__grok_cast},
    {"small/groq.cast", small__groq_cast, sizeof small__groq_cast},
    {"small/hermes.cast", small__hermes_cast, sizeof small__hermes_cast},
    {"small/huggingFace.cast", small__huggingface_cast, sizeof small__huggingface_cast},
    {"small/hunyuan.cast", small__hunyuan_cast, sizeof small__hunyuan_cast},
    {"small/ibm.cast", small__ibm_cast, sizeof small__ibm_cast},
    {"small/inception.cast", small__inception_cast, sizeof small__inception_cast},
    {"small/indigoCrane.cast", small__indigocrane_cast, sizeof small__indigocrane_cast},
    {"small/indigoDragon.cast", small__indigodragon_cast, sizeof small__indigodragon_cast},
    {"small/indigoHare.cast", small__indigohare_cast, sizeof small__indigohare_cast},
    {"small/indigoKoi.cast", small__indigokoi_cast, sizeof small__indigokoi_cast},
    {"small/indigoOwl.cast", small__indigoowl_cast, sizeof small__indigoowl_cast},
    {"small/indigoWolf.cast", small__indigowolf_cast, sizeof small__indigowolf_cast},
    {"small/ivoryBishop.cast", small__ivorybishop_cast, sizeof small__ivorybishop_cast},
    {"small/ivoryKing.cast", small__ivoryking_cast, sizeof small__ivoryking_cast},
    {"small/ivoryKnight.cast", small__ivoryknight_cast, sizeof small__ivoryknight_cast},
    {"small/ivoryPawn.cast", small__ivorypawn_cast, sizeof small__ivorypawn_cast},
    {"small/ivoryQueen.cast", small__ivoryqueen_cast, sizeof small__ivoryqueen_cast},
    {"small/ivoryRook.cast", small__ivoryrook_cast, sizeof small__ivoryrook_cast},
    {"small/jadeBishop.cast", small__jadebishop_cast, sizeof small__jadebishop_cast},
    {"small/jadeKing.cast", small__jadeking_cast, sizeof small__jadeking_cast},
    {"small/jadeKnight.cast", small__jadeknight_cast, sizeof small__jadeknight_cast},
    {"small/jadePawn.cast", small__jadepawn_cast, sizeof small__jadepawn_cast},
    {"small/jadeQueen.cast", small__jadequeen_cast, sizeof small__jadequeen_cast},
    {"small/jadeRook.cast", small__jaderook_cast, sizeof small__jaderook_cast},
    {"small/kimi.cast", small__kimi_cast, sizeof small__kimi_cast},
    {"small/kiro.cast", small__kiro_cast, sizeof small__kiro_cast},
    {"small/ling.cast", small__ling_cast, sizeof small__ling_cast},
    {"small/liquid.cast", small__liquid_cast, sizeof small__liquid_cast},
    {"small/meta.cast", small__meta_cast, sizeof small__meta_cast},
    {"small/microsoft.cast", small__microsoft_cast, sizeof small__microsoft_cast},
    {"small/miniMax.cast", small__minimax_cast, sizeof small__minimax_cast},
    {"small/mistral.cast", small__mistral_cast, sizeof small__mistral_cast},
    {"small/moonshot.cast", small__moonshot_cast, sizeof small__moonshot_cast},
    {"small/morph.cast", small__morph_cast, sizeof small__morph_cast},
    {"small/nebius.cast", small__nebius_cast, sizeof small__nebius_cast},
    {"small/nous.cast", small__nous_cast, sizeof small__nous_cast},
    {"small/nova.cast", small__nova_cast, sizeof small__nova_cast},
    {"small/novita.cast", small__novita_cast, sizeof small__novita_cast},
    {"small/nvidia.cast", small__nvidia_cast, sizeof small__nvidia_cast},
    {"small/ohMyPi.cast", small__ohmypi_cast, sizeof small__ohmypi_cast},
    {"small/ollama.cast", small__ollama_cast, sizeof small__ollama_cast},
    {"small/onyxBishop.cast", small__onyxbishop_cast, sizeof small__onyxbishop_cast},
    {"small/onyxKing.cast", small__onyxking_cast, sizeof small__onyxking_cast},
    {"small/onyxKnight.cast", small__onyxknight_cast, sizeof small__onyxknight_cast},
    {"small/onyxPawn.cast", small__onyxpawn_cast, sizeof small__onyxpawn_cast},
    {"small/onyxQueen.cast", small__onyxqueen_cast, sizeof small__onyxqueen_cast},
    {"small/onyxRook.cast", small__onyxrook_cast, sizeof small__onyxrook_cast},
    {"small/openAI.cast", small__openai_cast, sizeof small__openai_cast},
    {"small/openCode.cast", small__opencode_cast, sizeof small__opencode_cast},
    {"small/openRouter.cast", small__openrouter_cast, sizeof small__openrouter_cast},
    {"small/perceptron.cast", small__perceptron_cast, sizeof small__perceptron_cast},
    {"small/perplexity.cast", small__perplexity_cast, sizeof small__perplexity_cast},
    {"small/qwen.cast", small__qwen_cast, sizeof small__qwen_cast},
    {"small/reflection.cast", small__reflection_cast, sizeof small__reflection_cast},
    {"small/reka.cast", small__reka_cast, sizeof small__reka_cast},
    {"small/relace.cast", small__relace_cast, sizeof small__relace_cast},
    {"small/roseCrane.cast", small__rosecrane_cast, sizeof small__rosecrane_cast},
    {"small/roseDragon.cast", small__rosedragon_cast, sizeof small__rosedragon_cast},
    {"small/roseHare.cast", small__rosehare_cast, sizeof small__rosehare_cast},
    {"small/roseKoi.cast", small__rosekoi_cast, sizeof small__rosekoi_cast},
    {"small/roseOwl.cast", small__roseowl_cast, sizeof small__roseowl_cast},
    {"small/roseWolf.cast", small__rosewolf_cast, sizeof small__rosewolf_cast},
    {"small/rubyBishop.cast", small__rubybishop_cast, sizeof small__rubybishop_cast},
    {"small/rubyKing.cast", small__rubyking_cast, sizeof small__rubyking_cast},
    {"small/rubyKnight.cast", small__rubyknight_cast, sizeof small__rubyknight_cast},
    {"small/rubyPawn.cast", small__rubypawn_cast, sizeof small__rubypawn_cast},
    {"small/rubyQueen.cast", small__rubyqueen_cast, sizeof small__rubyqueen_cast},
    {"small/rubyRook.cast", small__rubyrook_cast, sizeof small__rubyrook_cast},
    {"small/sakana.cast", small__sakana_cast, sizeof small__sakana_cast},
    {"small/snowCrane.cast", small__snowcrane_cast, sizeof small__snowcrane_cast},
    {"small/snowDragon.cast", small__snowdragon_cast, sizeof small__snowdragon_cast},
    {"small/snowHare.cast", small__snowhare_cast, sizeof small__snowhare_cast},
    {"small/snowKoi.cast", small__snowkoi_cast, sizeof small__snowkoi_cast},
    {"small/snowOwl.cast", small__snowowl_cast, sizeof small__snowowl_cast},
    {"small/snowWolf.cast", small__snowwolf_cast, sizeof small__snowwolf_cast},
    {"small/starBlackBishop.cast", small__starblackbishop_cast, sizeof small__starblackbishop_cast},
    {"small/starBlackKing.cast", small__starblackking_cast, sizeof small__starblackking_cast},
    {"small/starBlackKnight.cast", small__starblackknight_cast, sizeof small__starblackknight_cast},
    {"small/starBlackPawn.cast", small__starblackpawn_cast, sizeof small__starblackpawn_cast},
    {"small/starBlackQueen.cast", small__starblackqueen_cast, sizeof small__starblackqueen_cast},
    {"small/starBlackRook.cast", small__starblackrook_cast, sizeof small__starblackrook_cast},
    {"small/starGreenBishop.cast", small__stargreenbishop_cast, sizeof small__stargreenbishop_cast},
    {"small/starGreenKing.cast", small__stargreenking_cast, sizeof small__stargreenking_cast},
    {"small/starGreenKnight.cast", small__stargreenknight_cast, sizeof small__stargreenknight_cast},
    {"small/starGreenPawn.cast", small__stargreenpawn_cast, sizeof small__stargreenpawn_cast},
    {"small/starGreenQueen.cast", small__stargreenqueen_cast, sizeof small__stargreenqueen_cast},
    {"small/starGreenRook.cast", small__stargreenrook_cast, sizeof small__stargreenrook_cast},
    {"small/starRedBishop.cast", small__starredbishop_cast, sizeof small__starredbishop_cast},
    {"small/starRedKing.cast", small__starredking_cast, sizeof small__starredking_cast},
    {"small/starRedKnight.cast", small__starredknight_cast, sizeof small__starredknight_cast},
    {"small/starRedPawn.cast", small__starredpawn_cast, sizeof small__starredpawn_cast},
    {"small/starRedQueen.cast", small__starredqueen_cast, sizeof small__starredqueen_cast},
    {"small/starRedRook.cast", small__starredrook_cast, sizeof small__starredrook_cast},
    {"small/starWhiteBishop.cast", small__starwhitebishop_cast, sizeof small__starwhitebishop_cast},
    {"small/starWhiteKing.cast", small__starwhiteking_cast, sizeof small__starwhiteking_cast},
    {"small/starWhiteKnight.cast", small__starwhiteknight_cast, sizeof small__starwhiteknight_cast},
    {"small/starWhitePawn.cast", small__starwhitepawn_cast, sizeof small__starwhitepawn_cast},
    {"small/starWhiteQueen.cast", small__starwhitequeen_cast, sizeof small__starwhitequeen_cast},
    {"small/starWhiteRook.cast", small__starwhiterook_cast, sizeof small__starwhiterook_cast},
    {"small/stepFun.cast", small__stepfun_cast, sizeof small__stepfun_cast},
    {"small/together.cast", small__together_cast, sizeof small__together_cast},
    {"small/upstage.cast", small__upstage_cast, sizeof small__upstage_cast},
    {"small/vercel.cast", small__vercel_cast, sizeof small__vercel_cast},
    {"small/vertexAI.cast", small__vertexai_cast, sizeof small__vertexai_cast},
    {"small/xAI.cast", small__xai_cast, sizeof small__xai_cast},
    {"small/xiaomi.cast", small__xiaomi_cast, sizeof small__xiaomi_cast},
    {"small/zai.cast", small__zai_cast, sizeof small__zai_cast},
};

const TSCastShelf ts_cast_small = {files, sizeof files / sizeof *files};
