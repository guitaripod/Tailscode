#include "shelf.h"

#pragma clang diagnostic ignored "-Wc23-extensions"

static const _Alignas(16) uint8_t large__ai21_alpha_jpg[] = {
#embed "large/ai21.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ai21_color_jpg[] = {
#embed "large/ai21.color.jpg"
};
static const _Alignas(16) uint8_t large__ai21_normal_jpg[] = {
#embed "large/ai21.normal.jpg"
};
static const _Alignas(16) uint8_t large__aionlabs_alpha_jpg[] = {
#embed "large/aionLabs.alpha.jpg"
};
static const _Alignas(16) uint8_t large__aionlabs_color_jpg[] = {
#embed "large/aionLabs.color.jpg"
};
static const _Alignas(16) uint8_t large__aionlabs_normal_jpg[] = {
#embed "large/aionLabs.normal.jpg"
};
static const _Alignas(16) uint8_t large__anthropic_alpha_jpg[] = {
#embed "large/anthropic.alpha.jpg"
};
static const _Alignas(16) uint8_t large__anthropic_color_jpg[] = {
#embed "large/anthropic.color.jpg"
};
static const _Alignas(16) uint8_t large__anthropic_normal_jpg[] = {
#embed "large/anthropic.normal.jpg"
};
static const _Alignas(16) uint8_t large__antigravity_alpha_jpg[] = {
#embed "large/antigravity.alpha.jpg"
};
static const _Alignas(16) uint8_t large__antigravity_color_jpg[] = {
#embed "large/antigravity.color.jpg"
};
static const _Alignas(16) uint8_t large__antigravity_normal_jpg[] = {
#embed "large/antigravity.normal.jpg"
};
static const _Alignas(16) uint8_t large__appleintelligence_alpha_jpg[] = {
#embed "large/appleIntelligence.alpha.jpg"
};
static const _Alignas(16) uint8_t large__appleintelligence_color_jpg[] = {
#embed "large/appleIntelligence.color.jpg"
};
static const _Alignas(16) uint8_t large__appleintelligence_normal_jpg[] = {
#embed "large/appleIntelligence.normal.jpg"
};
static const _Alignas(16) uint8_t large__baidu_alpha_jpg[] = {
#embed "large/baidu.alpha.jpg"
};
static const _Alignas(16) uint8_t large__baidu_color_jpg[] = {
#embed "large/baidu.color.jpg"
};
static const _Alignas(16) uint8_t large__baidu_normal_jpg[] = {
#embed "large/baidu.normal.jpg"
};
static const _Alignas(16) uint8_t large__bedrock_alpha_jpg[] = {
#embed "large/bedrock.alpha.jpg"
};
static const _Alignas(16) uint8_t large__bedrock_color_jpg[] = {
#embed "large/bedrock.color.jpg"
};
static const _Alignas(16) uint8_t large__bedrock_normal_jpg[] = {
#embed "large/bedrock.normal.jpg"
};
static const _Alignas(16) uint8_t large__bytedance_alpha_jpg[] = {
#embed "large/byteDance.alpha.jpg"
};
static const _Alignas(16) uint8_t large__bytedance_color_jpg[] = {
#embed "large/byteDance.color.jpg"
};
static const _Alignas(16) uint8_t large__bytedance_normal_jpg[] = {
#embed "large/byteDance.normal.jpg"
};
static const _Alignas(16) uint8_t large__cerebras_alpha_jpg[] = {
#embed "large/cerebras.alpha.jpg"
};
static const _Alignas(16) uint8_t large__cerebras_color_jpg[] = {
#embed "large/cerebras.color.jpg"
};
static const _Alignas(16) uint8_t large__cerebras_normal_jpg[] = {
#embed "large/cerebras.normal.jpg"
};
static const _Alignas(16) uint8_t large__claude_alpha_jpg[] = {
#embed "large/claude.alpha.jpg"
};
static const _Alignas(16) uint8_t large__claude_color_jpg[] = {
#embed "large/claude.color.jpg"
};
static const _Alignas(16) uint8_t large__claude_normal_jpg[] = {
#embed "large/claude.normal.jpg"
};
static const _Alignas(16) uint8_t large__claudecode_alpha_jpg[] = {
#embed "large/claudeCode.alpha.jpg"
};
static const _Alignas(16) uint8_t large__claudecode_color_jpg[] = {
#embed "large/claudeCode.color.jpg"
};
static const _Alignas(16) uint8_t large__claudecode_normal_jpg[] = {
#embed "large/claudeCode.normal.jpg"
};
static const _Alignas(16) uint8_t large__cloudflare_alpha_jpg[] = {
#embed "large/cloudflare.alpha.jpg"
};
static const _Alignas(16) uint8_t large__cloudflare_color_jpg[] = {
#embed "large/cloudflare.color.jpg"
};
static const _Alignas(16) uint8_t large__cloudflare_normal_jpg[] = {
#embed "large/cloudflare.normal.jpg"
};
static const _Alignas(16) uint8_t large__codex_alpha_jpg[] = {
#embed "large/codex.alpha.jpg"
};
static const _Alignas(16) uint8_t large__codex_color_jpg[] = {
#embed "large/codex.color.jpg"
};
static const _Alignas(16) uint8_t large__codex_normal_jpg[] = {
#embed "large/codex.normal.jpg"
};
static const _Alignas(16) uint8_t large__cohere_alpha_jpg[] = {
#embed "large/cohere.alpha.jpg"
};
static const _Alignas(16) uint8_t large__cohere_color_jpg[] = {
#embed "large/cohere.color.jpg"
};
static const _Alignas(16) uint8_t large__cohere_normal_jpg[] = {
#embed "large/cohere.normal.jpg"
};
static const _Alignas(16) uint8_t large__copilot_alpha_jpg[] = {
#embed "large/copilot.alpha.jpg"
};
static const _Alignas(16) uint8_t large__copilot_color_jpg[] = {
#embed "large/copilot.color.jpg"
};
static const _Alignas(16) uint8_t large__copilot_normal_jpg[] = {
#embed "large/copilot.normal.jpg"
};
static const _Alignas(16) uint8_t large__cursor_alpha_jpg[] = {
#embed "large/cursor.alpha.jpg"
};
static const _Alignas(16) uint8_t large__cursor_color_jpg[] = {
#embed "large/cursor.color.jpg"
};
static const _Alignas(16) uint8_t large__cursor_normal_jpg[] = {
#embed "large/cursor.normal.jpg"
};
static const _Alignas(16) uint8_t large__deepinfra_alpha_jpg[] = {
#embed "large/deepInfra.alpha.jpg"
};
static const _Alignas(16) uint8_t large__deepinfra_color_jpg[] = {
#embed "large/deepInfra.color.jpg"
};
static const _Alignas(16) uint8_t large__deepinfra_normal_jpg[] = {
#embed "large/deepInfra.normal.jpg"
};
static const _Alignas(16) uint8_t large__deepseek_alpha_jpg[] = {
#embed "large/deepSeek.alpha.jpg"
};
static const _Alignas(16) uint8_t large__deepseek_color_jpg[] = {
#embed "large/deepSeek.color.jpg"
};
static const _Alignas(16) uint8_t large__deepseek_normal_jpg[] = {
#embed "large/deepSeek.normal.jpg"
};
static const _Alignas(16) uint8_t large__ferncrane_alpha_jpg[] = {
#embed "large/fernCrane.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ferncrane_color_jpg[] = {
#embed "large/fernCrane.color.jpg"
};
static const _Alignas(16) uint8_t large__ferncrane_normal_jpg[] = {
#embed "large/fernCrane.normal.jpg"
};
static const _Alignas(16) uint8_t large__ferndragon_alpha_jpg[] = {
#embed "large/fernDragon.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ferndragon_color_jpg[] = {
#embed "large/fernDragon.color.jpg"
};
static const _Alignas(16) uint8_t large__ferndragon_normal_jpg[] = {
#embed "large/fernDragon.normal.jpg"
};
static const _Alignas(16) uint8_t large__fernhare_alpha_jpg[] = {
#embed "large/fernHare.alpha.jpg"
};
static const _Alignas(16) uint8_t large__fernhare_color_jpg[] = {
#embed "large/fernHare.color.jpg"
};
static const _Alignas(16) uint8_t large__fernhare_normal_jpg[] = {
#embed "large/fernHare.normal.jpg"
};
static const _Alignas(16) uint8_t large__fernkoi_alpha_jpg[] = {
#embed "large/fernKoi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__fernkoi_color_jpg[] = {
#embed "large/fernKoi.color.jpg"
};
static const _Alignas(16) uint8_t large__fernkoi_normal_jpg[] = {
#embed "large/fernKoi.normal.jpg"
};
static const _Alignas(16) uint8_t large__fernowl_alpha_jpg[] = {
#embed "large/fernOwl.alpha.jpg"
};
static const _Alignas(16) uint8_t large__fernowl_color_jpg[] = {
#embed "large/fernOwl.color.jpg"
};
static const _Alignas(16) uint8_t large__fernowl_normal_jpg[] = {
#embed "large/fernOwl.normal.jpg"
};
static const _Alignas(16) uint8_t large__fernwolf_alpha_jpg[] = {
#embed "large/fernWolf.alpha.jpg"
};
static const _Alignas(16) uint8_t large__fernwolf_color_jpg[] = {
#embed "large/fernWolf.color.jpg"
};
static const _Alignas(16) uint8_t large__fernwolf_normal_jpg[] = {
#embed "large/fernWolf.normal.jpg"
};
static const _Alignas(16) uint8_t large__fireworks_alpha_jpg[] = {
#embed "large/fireworks.alpha.jpg"
};
static const _Alignas(16) uint8_t large__fireworks_color_jpg[] = {
#embed "large/fireworks.color.jpg"
};
static const _Alignas(16) uint8_t large__fireworks_normal_jpg[] = {
#embed "large/fireworks.normal.jpg"
};
static const _Alignas(16) uint8_t large__gemini_alpha_jpg[] = {
#embed "large/gemini.alpha.jpg"
};
static const _Alignas(16) uint8_t large__gemini_color_jpg[] = {
#embed "large/gemini.color.jpg"
};
static const _Alignas(16) uint8_t large__gemini_normal_jpg[] = {
#embed "large/gemini.normal.jpg"
};
static const _Alignas(16) uint8_t large__gemma_alpha_jpg[] = {
#embed "large/gemma.alpha.jpg"
};
static const _Alignas(16) uint8_t large__gemma_color_jpg[] = {
#embed "large/gemma.color.jpg"
};
static const _Alignas(16) uint8_t large__gemma_normal_jpg[] = {
#embed "large/gemma.normal.jpg"
};
static const _Alignas(16) uint8_t large__github_alpha_jpg[] = {
#embed "large/github.alpha.jpg"
};
static const _Alignas(16) uint8_t large__github_color_jpg[] = {
#embed "large/github.color.jpg"
};
static const _Alignas(16) uint8_t large__github_normal_jpg[] = {
#embed "large/github.normal.jpg"
};
static const _Alignas(16) uint8_t large__goose_alpha_jpg[] = {
#embed "large/goose.alpha.jpg"
};
static const _Alignas(16) uint8_t large__goose_color_jpg[] = {
#embed "large/goose.color.jpg"
};
static const _Alignas(16) uint8_t large__goose_normal_jpg[] = {
#embed "large/goose.normal.jpg"
};
static const _Alignas(16) uint8_t large__grok_alpha_jpg[] = {
#embed "large/grok.alpha.jpg"
};
static const _Alignas(16) uint8_t large__grok_color_jpg[] = {
#embed "large/grok.color.jpg"
};
static const _Alignas(16) uint8_t large__grok_normal_jpg[] = {
#embed "large/grok.normal.jpg"
};
static const _Alignas(16) uint8_t large__groq_alpha_jpg[] = {
#embed "large/groq.alpha.jpg"
};
static const _Alignas(16) uint8_t large__groq_color_jpg[] = {
#embed "large/groq.color.jpg"
};
static const _Alignas(16) uint8_t large__groq_normal_jpg[] = {
#embed "large/groq.normal.jpg"
};
static const _Alignas(16) uint8_t large__hermes_alpha_jpg[] = {
#embed "large/hermes.alpha.jpg"
};
static const _Alignas(16) uint8_t large__hermes_color_jpg[] = {
#embed "large/hermes.color.jpg"
};
static const _Alignas(16) uint8_t large__hermes_normal_jpg[] = {
#embed "large/hermes.normal.jpg"
};
static const _Alignas(16) uint8_t large__huggingface_alpha_jpg[] = {
#embed "large/huggingFace.alpha.jpg"
};
static const _Alignas(16) uint8_t large__huggingface_color_jpg[] = {
#embed "large/huggingFace.color.jpg"
};
static const _Alignas(16) uint8_t large__huggingface_normal_jpg[] = {
#embed "large/huggingFace.normal.jpg"
};
static const _Alignas(16) uint8_t large__hunyuan_alpha_jpg[] = {
#embed "large/hunyuan.alpha.jpg"
};
static const _Alignas(16) uint8_t large__hunyuan_color_jpg[] = {
#embed "large/hunyuan.color.jpg"
};
static const _Alignas(16) uint8_t large__hunyuan_normal_jpg[] = {
#embed "large/hunyuan.normal.jpg"
};
static const _Alignas(16) uint8_t large__ibm_alpha_jpg[] = {
#embed "large/ibm.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ibm_color_jpg[] = {
#embed "large/ibm.color.jpg"
};
static const _Alignas(16) uint8_t large__ibm_normal_jpg[] = {
#embed "large/ibm.normal.jpg"
};
static const _Alignas(16) uint8_t large__inception_alpha_jpg[] = {
#embed "large/inception.alpha.jpg"
};
static const _Alignas(16) uint8_t large__inception_color_jpg[] = {
#embed "large/inception.color.jpg"
};
static const _Alignas(16) uint8_t large__inception_normal_jpg[] = {
#embed "large/inception.normal.jpg"
};
static const _Alignas(16) uint8_t large__indigocrane_alpha_jpg[] = {
#embed "large/indigoCrane.alpha.jpg"
};
static const _Alignas(16) uint8_t large__indigocrane_color_jpg[] = {
#embed "large/indigoCrane.color.jpg"
};
static const _Alignas(16) uint8_t large__indigocrane_normal_jpg[] = {
#embed "large/indigoCrane.normal.jpg"
};
static const _Alignas(16) uint8_t large__indigodragon_alpha_jpg[] = {
#embed "large/indigoDragon.alpha.jpg"
};
static const _Alignas(16) uint8_t large__indigodragon_color_jpg[] = {
#embed "large/indigoDragon.color.jpg"
};
static const _Alignas(16) uint8_t large__indigodragon_normal_jpg[] = {
#embed "large/indigoDragon.normal.jpg"
};
static const _Alignas(16) uint8_t large__indigohare_alpha_jpg[] = {
#embed "large/indigoHare.alpha.jpg"
};
static const _Alignas(16) uint8_t large__indigohare_color_jpg[] = {
#embed "large/indigoHare.color.jpg"
};
static const _Alignas(16) uint8_t large__indigohare_normal_jpg[] = {
#embed "large/indigoHare.normal.jpg"
};
static const _Alignas(16) uint8_t large__indigokoi_alpha_jpg[] = {
#embed "large/indigoKoi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__indigokoi_color_jpg[] = {
#embed "large/indigoKoi.color.jpg"
};
static const _Alignas(16) uint8_t large__indigokoi_normal_jpg[] = {
#embed "large/indigoKoi.normal.jpg"
};
static const _Alignas(16) uint8_t large__indigoowl_alpha_jpg[] = {
#embed "large/indigoOwl.alpha.jpg"
};
static const _Alignas(16) uint8_t large__indigoowl_color_jpg[] = {
#embed "large/indigoOwl.color.jpg"
};
static const _Alignas(16) uint8_t large__indigoowl_normal_jpg[] = {
#embed "large/indigoOwl.normal.jpg"
};
static const _Alignas(16) uint8_t large__indigowolf_alpha_jpg[] = {
#embed "large/indigoWolf.alpha.jpg"
};
static const _Alignas(16) uint8_t large__indigowolf_color_jpg[] = {
#embed "large/indigoWolf.color.jpg"
};
static const _Alignas(16) uint8_t large__indigowolf_normal_jpg[] = {
#embed "large/indigoWolf.normal.jpg"
};
static const _Alignas(16) uint8_t large__ivorybishop_alpha_jpg[] = {
#embed "large/ivoryBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ivorybishop_color_jpg[] = {
#embed "large/ivoryBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__ivorybishop_normal_jpg[] = {
#embed "large/ivoryBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__ivoryking_alpha_jpg[] = {
#embed "large/ivoryKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ivoryking_color_jpg[] = {
#embed "large/ivoryKing.color.jpg"
};
static const _Alignas(16) uint8_t large__ivoryking_normal_jpg[] = {
#embed "large/ivoryKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__ivoryknight_alpha_jpg[] = {
#embed "large/ivoryKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ivoryknight_color_jpg[] = {
#embed "large/ivoryKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__ivoryknight_normal_jpg[] = {
#embed "large/ivoryKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__ivorypawn_alpha_jpg[] = {
#embed "large/ivoryPawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ivorypawn_color_jpg[] = {
#embed "large/ivoryPawn.color.jpg"
};
static const _Alignas(16) uint8_t large__ivorypawn_normal_jpg[] = {
#embed "large/ivoryPawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__ivoryqueen_alpha_jpg[] = {
#embed "large/ivoryQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ivoryqueen_color_jpg[] = {
#embed "large/ivoryQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__ivoryqueen_normal_jpg[] = {
#embed "large/ivoryQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__ivoryrook_alpha_jpg[] = {
#embed "large/ivoryRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ivoryrook_color_jpg[] = {
#embed "large/ivoryRook.color.jpg"
};
static const _Alignas(16) uint8_t large__ivoryrook_normal_jpg[] = {
#embed "large/ivoryRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__jadebishop_alpha_jpg[] = {
#embed "large/jadeBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__jadebishop_color_jpg[] = {
#embed "large/jadeBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__jadebishop_normal_jpg[] = {
#embed "large/jadeBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__jadeking_alpha_jpg[] = {
#embed "large/jadeKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__jadeking_color_jpg[] = {
#embed "large/jadeKing.color.jpg"
};
static const _Alignas(16) uint8_t large__jadeking_normal_jpg[] = {
#embed "large/jadeKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__jadeknight_alpha_jpg[] = {
#embed "large/jadeKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__jadeknight_color_jpg[] = {
#embed "large/jadeKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__jadeknight_normal_jpg[] = {
#embed "large/jadeKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__jadepawn_alpha_jpg[] = {
#embed "large/jadePawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__jadepawn_color_jpg[] = {
#embed "large/jadePawn.color.jpg"
};
static const _Alignas(16) uint8_t large__jadepawn_normal_jpg[] = {
#embed "large/jadePawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__jadequeen_alpha_jpg[] = {
#embed "large/jadeQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__jadequeen_color_jpg[] = {
#embed "large/jadeQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__jadequeen_normal_jpg[] = {
#embed "large/jadeQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__jaderook_alpha_jpg[] = {
#embed "large/jadeRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__jaderook_color_jpg[] = {
#embed "large/jadeRook.color.jpg"
};
static const _Alignas(16) uint8_t large__jaderook_normal_jpg[] = {
#embed "large/jadeRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__kimi_alpha_jpg[] = {
#embed "large/kimi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__kimi_color_jpg[] = {
#embed "large/kimi.color.jpg"
};
static const _Alignas(16) uint8_t large__kimi_normal_jpg[] = {
#embed "large/kimi.normal.jpg"
};
static const _Alignas(16) uint8_t large__kiro_alpha_jpg[] = {
#embed "large/kiro.alpha.jpg"
};
static const _Alignas(16) uint8_t large__kiro_color_jpg[] = {
#embed "large/kiro.color.jpg"
};
static const _Alignas(16) uint8_t large__kiro_normal_jpg[] = {
#embed "large/kiro.normal.jpg"
};
static const _Alignas(16) uint8_t large__ling_alpha_jpg[] = {
#embed "large/ling.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ling_color_jpg[] = {
#embed "large/ling.color.jpg"
};
static const _Alignas(16) uint8_t large__ling_normal_jpg[] = {
#embed "large/ling.normal.jpg"
};
static const _Alignas(16) uint8_t large__liquid_alpha_jpg[] = {
#embed "large/liquid.alpha.jpg"
};
static const _Alignas(16) uint8_t large__liquid_color_jpg[] = {
#embed "large/liquid.color.jpg"
};
static const _Alignas(16) uint8_t large__liquid_normal_jpg[] = {
#embed "large/liquid.normal.jpg"
};
static const _Alignas(16) uint8_t large__meta_alpha_jpg[] = {
#embed "large/meta.alpha.jpg"
};
static const _Alignas(16) uint8_t large__meta_color_jpg[] = {
#embed "large/meta.color.jpg"
};
static const _Alignas(16) uint8_t large__meta_normal_jpg[] = {
#embed "large/meta.normal.jpg"
};
static const _Alignas(16) uint8_t large__microsoft_alpha_jpg[] = {
#embed "large/microsoft.alpha.jpg"
};
static const _Alignas(16) uint8_t large__microsoft_color_jpg[] = {
#embed "large/microsoft.color.jpg"
};
static const _Alignas(16) uint8_t large__microsoft_normal_jpg[] = {
#embed "large/microsoft.normal.jpg"
};
static const _Alignas(16) uint8_t large__minimax_alpha_jpg[] = {
#embed "large/miniMax.alpha.jpg"
};
static const _Alignas(16) uint8_t large__minimax_color_jpg[] = {
#embed "large/miniMax.color.jpg"
};
static const _Alignas(16) uint8_t large__minimax_normal_jpg[] = {
#embed "large/miniMax.normal.jpg"
};
static const _Alignas(16) uint8_t large__mistral_alpha_jpg[] = {
#embed "large/mistral.alpha.jpg"
};
static const _Alignas(16) uint8_t large__mistral_color_jpg[] = {
#embed "large/mistral.color.jpg"
};
static const _Alignas(16) uint8_t large__mistral_normal_jpg[] = {
#embed "large/mistral.normal.jpg"
};
static const _Alignas(16) uint8_t large__moonshot_alpha_jpg[] = {
#embed "large/moonshot.alpha.jpg"
};
static const _Alignas(16) uint8_t large__moonshot_color_jpg[] = {
#embed "large/moonshot.color.jpg"
};
static const _Alignas(16) uint8_t large__moonshot_normal_jpg[] = {
#embed "large/moonshot.normal.jpg"
};
static const _Alignas(16) uint8_t large__morph_alpha_jpg[] = {
#embed "large/morph.alpha.jpg"
};
static const _Alignas(16) uint8_t large__morph_color_jpg[] = {
#embed "large/morph.color.jpg"
};
static const _Alignas(16) uint8_t large__morph_normal_jpg[] = {
#embed "large/morph.normal.jpg"
};
static const _Alignas(16) uint8_t large__nebius_alpha_jpg[] = {
#embed "large/nebius.alpha.jpg"
};
static const _Alignas(16) uint8_t large__nebius_color_jpg[] = {
#embed "large/nebius.color.jpg"
};
static const _Alignas(16) uint8_t large__nebius_normal_jpg[] = {
#embed "large/nebius.normal.jpg"
};
static const _Alignas(16) uint8_t large__nous_alpha_jpg[] = {
#embed "large/nous.alpha.jpg"
};
static const _Alignas(16) uint8_t large__nous_color_jpg[] = {
#embed "large/nous.color.jpg"
};
static const _Alignas(16) uint8_t large__nous_normal_jpg[] = {
#embed "large/nous.normal.jpg"
};
static const _Alignas(16) uint8_t large__nova_alpha_jpg[] = {
#embed "large/nova.alpha.jpg"
};
static const _Alignas(16) uint8_t large__nova_color_jpg[] = {
#embed "large/nova.color.jpg"
};
static const _Alignas(16) uint8_t large__nova_normal_jpg[] = {
#embed "large/nova.normal.jpg"
};
static const _Alignas(16) uint8_t large__novita_alpha_jpg[] = {
#embed "large/novita.alpha.jpg"
};
static const _Alignas(16) uint8_t large__novita_color_jpg[] = {
#embed "large/novita.color.jpg"
};
static const _Alignas(16) uint8_t large__novita_normal_jpg[] = {
#embed "large/novita.normal.jpg"
};
static const _Alignas(16) uint8_t large__nvidia_alpha_jpg[] = {
#embed "large/nvidia.alpha.jpg"
};
static const _Alignas(16) uint8_t large__nvidia_color_jpg[] = {
#embed "large/nvidia.color.jpg"
};
static const _Alignas(16) uint8_t large__nvidia_normal_jpg[] = {
#embed "large/nvidia.normal.jpg"
};
static const _Alignas(16) uint8_t large__ohmypi_alpha_jpg[] = {
#embed "large/ohMyPi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ohmypi_color_jpg[] = {
#embed "large/ohMyPi.color.jpg"
};
static const _Alignas(16) uint8_t large__ohmypi_normal_jpg[] = {
#embed "large/ohMyPi.normal.jpg"
};
static const _Alignas(16) uint8_t large__ollama_alpha_jpg[] = {
#embed "large/ollama.alpha.jpg"
};
static const _Alignas(16) uint8_t large__ollama_color_jpg[] = {
#embed "large/ollama.color.jpg"
};
static const _Alignas(16) uint8_t large__ollama_normal_jpg[] = {
#embed "large/ollama.normal.jpg"
};
static const _Alignas(16) uint8_t large__onyxbishop_alpha_jpg[] = {
#embed "large/onyxBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__onyxbishop_color_jpg[] = {
#embed "large/onyxBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__onyxbishop_normal_jpg[] = {
#embed "large/onyxBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__onyxking_alpha_jpg[] = {
#embed "large/onyxKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__onyxking_color_jpg[] = {
#embed "large/onyxKing.color.jpg"
};
static const _Alignas(16) uint8_t large__onyxking_normal_jpg[] = {
#embed "large/onyxKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__onyxknight_alpha_jpg[] = {
#embed "large/onyxKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__onyxknight_color_jpg[] = {
#embed "large/onyxKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__onyxknight_normal_jpg[] = {
#embed "large/onyxKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__onyxpawn_alpha_jpg[] = {
#embed "large/onyxPawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__onyxpawn_color_jpg[] = {
#embed "large/onyxPawn.color.jpg"
};
static const _Alignas(16) uint8_t large__onyxpawn_normal_jpg[] = {
#embed "large/onyxPawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__onyxqueen_alpha_jpg[] = {
#embed "large/onyxQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__onyxqueen_color_jpg[] = {
#embed "large/onyxQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__onyxqueen_normal_jpg[] = {
#embed "large/onyxQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__onyxrook_alpha_jpg[] = {
#embed "large/onyxRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__onyxrook_color_jpg[] = {
#embed "large/onyxRook.color.jpg"
};
static const _Alignas(16) uint8_t large__onyxrook_normal_jpg[] = {
#embed "large/onyxRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__openai_alpha_jpg[] = {
#embed "large/openAI.alpha.jpg"
};
static const _Alignas(16) uint8_t large__openai_color_jpg[] = {
#embed "large/openAI.color.jpg"
};
static const _Alignas(16) uint8_t large__openai_normal_jpg[] = {
#embed "large/openAI.normal.jpg"
};
static const _Alignas(16) uint8_t large__opencode_alpha_jpg[] = {
#embed "large/openCode.alpha.jpg"
};
static const _Alignas(16) uint8_t large__opencode_color_jpg[] = {
#embed "large/openCode.color.jpg"
};
static const _Alignas(16) uint8_t large__opencode_normal_jpg[] = {
#embed "large/openCode.normal.jpg"
};
static const _Alignas(16) uint8_t large__openrouter_alpha_jpg[] = {
#embed "large/openRouter.alpha.jpg"
};
static const _Alignas(16) uint8_t large__openrouter_color_jpg[] = {
#embed "large/openRouter.color.jpg"
};
static const _Alignas(16) uint8_t large__openrouter_normal_jpg[] = {
#embed "large/openRouter.normal.jpg"
};
static const _Alignas(16) uint8_t large__perceptron_alpha_jpg[] = {
#embed "large/perceptron.alpha.jpg"
};
static const _Alignas(16) uint8_t large__perceptron_color_jpg[] = {
#embed "large/perceptron.color.jpg"
};
static const _Alignas(16) uint8_t large__perceptron_normal_jpg[] = {
#embed "large/perceptron.normal.jpg"
};
static const _Alignas(16) uint8_t large__perplexity_alpha_jpg[] = {
#embed "large/perplexity.alpha.jpg"
};
static const _Alignas(16) uint8_t large__perplexity_color_jpg[] = {
#embed "large/perplexity.color.jpg"
};
static const _Alignas(16) uint8_t large__perplexity_normal_jpg[] = {
#embed "large/perplexity.normal.jpg"
};
static const _Alignas(16) uint8_t large__qwen_alpha_jpg[] = {
#embed "large/qwen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__qwen_color_jpg[] = {
#embed "large/qwen.color.jpg"
};
static const _Alignas(16) uint8_t large__qwen_normal_jpg[] = {
#embed "large/qwen.normal.jpg"
};
static const _Alignas(16) uint8_t large__reflection_alpha_jpg[] = {
#embed "large/reflection.alpha.jpg"
};
static const _Alignas(16) uint8_t large__reflection_color_jpg[] = {
#embed "large/reflection.color.jpg"
};
static const _Alignas(16) uint8_t large__reflection_normal_jpg[] = {
#embed "large/reflection.normal.jpg"
};
static const _Alignas(16) uint8_t large__reka_alpha_jpg[] = {
#embed "large/reka.alpha.jpg"
};
static const _Alignas(16) uint8_t large__reka_color_jpg[] = {
#embed "large/reka.color.jpg"
};
static const _Alignas(16) uint8_t large__reka_normal_jpg[] = {
#embed "large/reka.normal.jpg"
};
static const _Alignas(16) uint8_t large__relace_alpha_jpg[] = {
#embed "large/relace.alpha.jpg"
};
static const _Alignas(16) uint8_t large__relace_color_jpg[] = {
#embed "large/relace.color.jpg"
};
static const _Alignas(16) uint8_t large__relace_normal_jpg[] = {
#embed "large/relace.normal.jpg"
};
static const _Alignas(16) uint8_t large__rosecrane_alpha_jpg[] = {
#embed "large/roseCrane.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rosecrane_color_jpg[] = {
#embed "large/roseCrane.color.jpg"
};
static const _Alignas(16) uint8_t large__rosecrane_normal_jpg[] = {
#embed "large/roseCrane.normal.jpg"
};
static const _Alignas(16) uint8_t large__rosedragon_alpha_jpg[] = {
#embed "large/roseDragon.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rosedragon_color_jpg[] = {
#embed "large/roseDragon.color.jpg"
};
static const _Alignas(16) uint8_t large__rosedragon_normal_jpg[] = {
#embed "large/roseDragon.normal.jpg"
};
static const _Alignas(16) uint8_t large__rosehare_alpha_jpg[] = {
#embed "large/roseHare.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rosehare_color_jpg[] = {
#embed "large/roseHare.color.jpg"
};
static const _Alignas(16) uint8_t large__rosehare_normal_jpg[] = {
#embed "large/roseHare.normal.jpg"
};
static const _Alignas(16) uint8_t large__rosekoi_alpha_jpg[] = {
#embed "large/roseKoi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rosekoi_color_jpg[] = {
#embed "large/roseKoi.color.jpg"
};
static const _Alignas(16) uint8_t large__rosekoi_normal_jpg[] = {
#embed "large/roseKoi.normal.jpg"
};
static const _Alignas(16) uint8_t large__roseowl_alpha_jpg[] = {
#embed "large/roseOwl.alpha.jpg"
};
static const _Alignas(16) uint8_t large__roseowl_color_jpg[] = {
#embed "large/roseOwl.color.jpg"
};
static const _Alignas(16) uint8_t large__roseowl_normal_jpg[] = {
#embed "large/roseOwl.normal.jpg"
};
static const _Alignas(16) uint8_t large__rosewolf_alpha_jpg[] = {
#embed "large/roseWolf.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rosewolf_color_jpg[] = {
#embed "large/roseWolf.color.jpg"
};
static const _Alignas(16) uint8_t large__rosewolf_normal_jpg[] = {
#embed "large/roseWolf.normal.jpg"
};
static const _Alignas(16) uint8_t large__rubybishop_alpha_jpg[] = {
#embed "large/rubyBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rubybishop_color_jpg[] = {
#embed "large/rubyBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__rubybishop_normal_jpg[] = {
#embed "large/rubyBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__rubyking_alpha_jpg[] = {
#embed "large/rubyKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rubyking_color_jpg[] = {
#embed "large/rubyKing.color.jpg"
};
static const _Alignas(16) uint8_t large__rubyking_normal_jpg[] = {
#embed "large/rubyKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__rubyknight_alpha_jpg[] = {
#embed "large/rubyKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rubyknight_color_jpg[] = {
#embed "large/rubyKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__rubyknight_normal_jpg[] = {
#embed "large/rubyKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__rubypawn_alpha_jpg[] = {
#embed "large/rubyPawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rubypawn_color_jpg[] = {
#embed "large/rubyPawn.color.jpg"
};
static const _Alignas(16) uint8_t large__rubypawn_normal_jpg[] = {
#embed "large/rubyPawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__rubyqueen_alpha_jpg[] = {
#embed "large/rubyQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rubyqueen_color_jpg[] = {
#embed "large/rubyQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__rubyqueen_normal_jpg[] = {
#embed "large/rubyQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__rubyrook_alpha_jpg[] = {
#embed "large/rubyRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__rubyrook_color_jpg[] = {
#embed "large/rubyRook.color.jpg"
};
static const _Alignas(16) uint8_t large__rubyrook_normal_jpg[] = {
#embed "large/rubyRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__sakana_alpha_jpg[] = {
#embed "large/sakana.alpha.jpg"
};
static const _Alignas(16) uint8_t large__sakana_color_jpg[] = {
#embed "large/sakana.color.jpg"
};
static const _Alignas(16) uint8_t large__sakana_normal_jpg[] = {
#embed "large/sakana.normal.jpg"
};
static const _Alignas(16) uint8_t large__snowcrane_alpha_jpg[] = {
#embed "large/snowCrane.alpha.jpg"
};
static const _Alignas(16) uint8_t large__snowcrane_color_jpg[] = {
#embed "large/snowCrane.color.jpg"
};
static const _Alignas(16) uint8_t large__snowcrane_normal_jpg[] = {
#embed "large/snowCrane.normal.jpg"
};
static const _Alignas(16) uint8_t large__snowdragon_alpha_jpg[] = {
#embed "large/snowDragon.alpha.jpg"
};
static const _Alignas(16) uint8_t large__snowdragon_color_jpg[] = {
#embed "large/snowDragon.color.jpg"
};
static const _Alignas(16) uint8_t large__snowdragon_normal_jpg[] = {
#embed "large/snowDragon.normal.jpg"
};
static const _Alignas(16) uint8_t large__snowhare_alpha_jpg[] = {
#embed "large/snowHare.alpha.jpg"
};
static const _Alignas(16) uint8_t large__snowhare_color_jpg[] = {
#embed "large/snowHare.color.jpg"
};
static const _Alignas(16) uint8_t large__snowhare_normal_jpg[] = {
#embed "large/snowHare.normal.jpg"
};
static const _Alignas(16) uint8_t large__snowkoi_alpha_jpg[] = {
#embed "large/snowKoi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__snowkoi_color_jpg[] = {
#embed "large/snowKoi.color.jpg"
};
static const _Alignas(16) uint8_t large__snowkoi_normal_jpg[] = {
#embed "large/snowKoi.normal.jpg"
};
static const _Alignas(16) uint8_t large__snowowl_alpha_jpg[] = {
#embed "large/snowOwl.alpha.jpg"
};
static const _Alignas(16) uint8_t large__snowowl_color_jpg[] = {
#embed "large/snowOwl.color.jpg"
};
static const _Alignas(16) uint8_t large__snowowl_normal_jpg[] = {
#embed "large/snowOwl.normal.jpg"
};
static const _Alignas(16) uint8_t large__snowwolf_alpha_jpg[] = {
#embed "large/snowWolf.alpha.jpg"
};
static const _Alignas(16) uint8_t large__snowwolf_color_jpg[] = {
#embed "large/snowWolf.color.jpg"
};
static const _Alignas(16) uint8_t large__snowwolf_normal_jpg[] = {
#embed "large/snowWolf.normal.jpg"
};
static const _Alignas(16) uint8_t large__starblackbishop_alpha_jpg[] = {
#embed "large/starBlackBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starblackbishop_color_jpg[] = {
#embed "large/starBlackBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__starblackbishop_normal_jpg[] = {
#embed "large/starBlackBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__starblackking_alpha_jpg[] = {
#embed "large/starBlackKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starblackking_color_jpg[] = {
#embed "large/starBlackKing.color.jpg"
};
static const _Alignas(16) uint8_t large__starblackking_normal_jpg[] = {
#embed "large/starBlackKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__starblackknight_alpha_jpg[] = {
#embed "large/starBlackKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starblackknight_color_jpg[] = {
#embed "large/starBlackKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__starblackknight_normal_jpg[] = {
#embed "large/starBlackKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__starblackpawn_alpha_jpg[] = {
#embed "large/starBlackPawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starblackpawn_color_jpg[] = {
#embed "large/starBlackPawn.color.jpg"
};
static const _Alignas(16) uint8_t large__starblackpawn_normal_jpg[] = {
#embed "large/starBlackPawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__starblackqueen_alpha_jpg[] = {
#embed "large/starBlackQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starblackqueen_color_jpg[] = {
#embed "large/starBlackQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__starblackqueen_normal_jpg[] = {
#embed "large/starBlackQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__starblackrook_alpha_jpg[] = {
#embed "large/starBlackRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starblackrook_color_jpg[] = {
#embed "large/starBlackRook.color.jpg"
};
static const _Alignas(16) uint8_t large__starblackrook_normal_jpg[] = {
#embed "large/starBlackRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__stargreenbishop_alpha_jpg[] = {
#embed "large/starGreenBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stargreenbishop_color_jpg[] = {
#embed "large/starGreenBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__stargreenbishop_normal_jpg[] = {
#embed "large/starGreenBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__stargreenking_alpha_jpg[] = {
#embed "large/starGreenKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stargreenking_color_jpg[] = {
#embed "large/starGreenKing.color.jpg"
};
static const _Alignas(16) uint8_t large__stargreenking_normal_jpg[] = {
#embed "large/starGreenKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__stargreenknight_alpha_jpg[] = {
#embed "large/starGreenKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stargreenknight_color_jpg[] = {
#embed "large/starGreenKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__stargreenknight_normal_jpg[] = {
#embed "large/starGreenKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__stargreenpawn_alpha_jpg[] = {
#embed "large/starGreenPawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stargreenpawn_color_jpg[] = {
#embed "large/starGreenPawn.color.jpg"
};
static const _Alignas(16) uint8_t large__stargreenpawn_normal_jpg[] = {
#embed "large/starGreenPawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__stargreenqueen_alpha_jpg[] = {
#embed "large/starGreenQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stargreenqueen_color_jpg[] = {
#embed "large/starGreenQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__stargreenqueen_normal_jpg[] = {
#embed "large/starGreenQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__stargreenrook_alpha_jpg[] = {
#embed "large/starGreenRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stargreenrook_color_jpg[] = {
#embed "large/starGreenRook.color.jpg"
};
static const _Alignas(16) uint8_t large__stargreenrook_normal_jpg[] = {
#embed "large/starGreenRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__starredbishop_alpha_jpg[] = {
#embed "large/starRedBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starredbishop_color_jpg[] = {
#embed "large/starRedBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__starredbishop_normal_jpg[] = {
#embed "large/starRedBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__starredking_alpha_jpg[] = {
#embed "large/starRedKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starredking_color_jpg[] = {
#embed "large/starRedKing.color.jpg"
};
static const _Alignas(16) uint8_t large__starredking_normal_jpg[] = {
#embed "large/starRedKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__starredknight_alpha_jpg[] = {
#embed "large/starRedKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starredknight_color_jpg[] = {
#embed "large/starRedKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__starredknight_normal_jpg[] = {
#embed "large/starRedKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__starredpawn_alpha_jpg[] = {
#embed "large/starRedPawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starredpawn_color_jpg[] = {
#embed "large/starRedPawn.color.jpg"
};
static const _Alignas(16) uint8_t large__starredpawn_normal_jpg[] = {
#embed "large/starRedPawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__starredqueen_alpha_jpg[] = {
#embed "large/starRedQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starredqueen_color_jpg[] = {
#embed "large/starRedQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__starredqueen_normal_jpg[] = {
#embed "large/starRedQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__starredrook_alpha_jpg[] = {
#embed "large/starRedRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starredrook_color_jpg[] = {
#embed "large/starRedRook.color.jpg"
};
static const _Alignas(16) uint8_t large__starredrook_normal_jpg[] = {
#embed "large/starRedRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__starwhitebishop_alpha_jpg[] = {
#embed "large/starWhiteBishop.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starwhitebishop_color_jpg[] = {
#embed "large/starWhiteBishop.color.jpg"
};
static const _Alignas(16) uint8_t large__starwhitebishop_normal_jpg[] = {
#embed "large/starWhiteBishop.normal.jpg"
};
static const _Alignas(16) uint8_t large__starwhiteking_alpha_jpg[] = {
#embed "large/starWhiteKing.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starwhiteking_color_jpg[] = {
#embed "large/starWhiteKing.color.jpg"
};
static const _Alignas(16) uint8_t large__starwhiteking_normal_jpg[] = {
#embed "large/starWhiteKing.normal.jpg"
};
static const _Alignas(16) uint8_t large__starwhiteknight_alpha_jpg[] = {
#embed "large/starWhiteKnight.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starwhiteknight_color_jpg[] = {
#embed "large/starWhiteKnight.color.jpg"
};
static const _Alignas(16) uint8_t large__starwhiteknight_normal_jpg[] = {
#embed "large/starWhiteKnight.normal.jpg"
};
static const _Alignas(16) uint8_t large__starwhitepawn_alpha_jpg[] = {
#embed "large/starWhitePawn.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starwhitepawn_color_jpg[] = {
#embed "large/starWhitePawn.color.jpg"
};
static const _Alignas(16) uint8_t large__starwhitepawn_normal_jpg[] = {
#embed "large/starWhitePawn.normal.jpg"
};
static const _Alignas(16) uint8_t large__starwhitequeen_alpha_jpg[] = {
#embed "large/starWhiteQueen.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starwhitequeen_color_jpg[] = {
#embed "large/starWhiteQueen.color.jpg"
};
static const _Alignas(16) uint8_t large__starwhitequeen_normal_jpg[] = {
#embed "large/starWhiteQueen.normal.jpg"
};
static const _Alignas(16) uint8_t large__starwhiterook_alpha_jpg[] = {
#embed "large/starWhiteRook.alpha.jpg"
};
static const _Alignas(16) uint8_t large__starwhiterook_color_jpg[] = {
#embed "large/starWhiteRook.color.jpg"
};
static const _Alignas(16) uint8_t large__starwhiterook_normal_jpg[] = {
#embed "large/starWhiteRook.normal.jpg"
};
static const _Alignas(16) uint8_t large__stepfun_alpha_jpg[] = {
#embed "large/stepFun.alpha.jpg"
};
static const _Alignas(16) uint8_t large__stepfun_color_jpg[] = {
#embed "large/stepFun.color.jpg"
};
static const _Alignas(16) uint8_t large__stepfun_normal_jpg[] = {
#embed "large/stepFun.normal.jpg"
};
static const _Alignas(16) uint8_t large__together_alpha_jpg[] = {
#embed "large/together.alpha.jpg"
};
static const _Alignas(16) uint8_t large__together_color_jpg[] = {
#embed "large/together.color.jpg"
};
static const _Alignas(16) uint8_t large__together_normal_jpg[] = {
#embed "large/together.normal.jpg"
};
static const _Alignas(16) uint8_t large__upstage_alpha_jpg[] = {
#embed "large/upstage.alpha.jpg"
};
static const _Alignas(16) uint8_t large__upstage_color_jpg[] = {
#embed "large/upstage.color.jpg"
};
static const _Alignas(16) uint8_t large__upstage_normal_jpg[] = {
#embed "large/upstage.normal.jpg"
};
static const _Alignas(16) uint8_t large__vercel_alpha_jpg[] = {
#embed "large/vercel.alpha.jpg"
};
static const _Alignas(16) uint8_t large__vercel_color_jpg[] = {
#embed "large/vercel.color.jpg"
};
static const _Alignas(16) uint8_t large__vercel_normal_jpg[] = {
#embed "large/vercel.normal.jpg"
};
static const _Alignas(16) uint8_t large__vertexai_alpha_jpg[] = {
#embed "large/vertexAI.alpha.jpg"
};
static const _Alignas(16) uint8_t large__vertexai_color_jpg[] = {
#embed "large/vertexAI.color.jpg"
};
static const _Alignas(16) uint8_t large__vertexai_normal_jpg[] = {
#embed "large/vertexAI.normal.jpg"
};
static const _Alignas(16) uint8_t large__xai_alpha_jpg[] = {
#embed "large/xAI.alpha.jpg"
};
static const _Alignas(16) uint8_t large__xai_color_jpg[] = {
#embed "large/xAI.color.jpg"
};
static const _Alignas(16) uint8_t large__xai_normal_jpg[] = {
#embed "large/xAI.normal.jpg"
};
static const _Alignas(16) uint8_t large__xiaomi_alpha_jpg[] = {
#embed "large/xiaomi.alpha.jpg"
};
static const _Alignas(16) uint8_t large__xiaomi_color_jpg[] = {
#embed "large/xiaomi.color.jpg"
};
static const _Alignas(16) uint8_t large__xiaomi_normal_jpg[] = {
#embed "large/xiaomi.normal.jpg"
};
static const _Alignas(16) uint8_t large__zai_alpha_jpg[] = {
#embed "large/zai.alpha.jpg"
};
static const _Alignas(16) uint8_t large__zai_color_jpg[] = {
#embed "large/zai.color.jpg"
};
static const _Alignas(16) uint8_t large__zai_normal_jpg[] = {
#embed "large/zai.normal.jpg"
};

static const TSCastFile files[] = {
    {"large/ai21.alpha.jpg", large__ai21_alpha_jpg, sizeof large__ai21_alpha_jpg},
    {"large/ai21.color.jpg", large__ai21_color_jpg, sizeof large__ai21_color_jpg},
    {"large/ai21.normal.jpg", large__ai21_normal_jpg, sizeof large__ai21_normal_jpg},
    {"large/aionLabs.alpha.jpg", large__aionlabs_alpha_jpg, sizeof large__aionlabs_alpha_jpg},
    {"large/aionLabs.color.jpg", large__aionlabs_color_jpg, sizeof large__aionlabs_color_jpg},
    {"large/aionLabs.normal.jpg", large__aionlabs_normal_jpg, sizeof large__aionlabs_normal_jpg},
    {"large/anthropic.alpha.jpg", large__anthropic_alpha_jpg, sizeof large__anthropic_alpha_jpg},
    {"large/anthropic.color.jpg", large__anthropic_color_jpg, sizeof large__anthropic_color_jpg},
    {"large/anthropic.normal.jpg", large__anthropic_normal_jpg, sizeof large__anthropic_normal_jpg},
    {"large/antigravity.alpha.jpg", large__antigravity_alpha_jpg, sizeof large__antigravity_alpha_jpg},
    {"large/antigravity.color.jpg", large__antigravity_color_jpg, sizeof large__antigravity_color_jpg},
    {"large/antigravity.normal.jpg", large__antigravity_normal_jpg, sizeof large__antigravity_normal_jpg},
    {"large/appleIntelligence.alpha.jpg", large__appleintelligence_alpha_jpg, sizeof large__appleintelligence_alpha_jpg},
    {"large/appleIntelligence.color.jpg", large__appleintelligence_color_jpg, sizeof large__appleintelligence_color_jpg},
    {"large/appleIntelligence.normal.jpg", large__appleintelligence_normal_jpg, sizeof large__appleintelligence_normal_jpg},
    {"large/baidu.alpha.jpg", large__baidu_alpha_jpg, sizeof large__baidu_alpha_jpg},
    {"large/baidu.color.jpg", large__baidu_color_jpg, sizeof large__baidu_color_jpg},
    {"large/baidu.normal.jpg", large__baidu_normal_jpg, sizeof large__baidu_normal_jpg},
    {"large/bedrock.alpha.jpg", large__bedrock_alpha_jpg, sizeof large__bedrock_alpha_jpg},
    {"large/bedrock.color.jpg", large__bedrock_color_jpg, sizeof large__bedrock_color_jpg},
    {"large/bedrock.normal.jpg", large__bedrock_normal_jpg, sizeof large__bedrock_normal_jpg},
    {"large/byteDance.alpha.jpg", large__bytedance_alpha_jpg, sizeof large__bytedance_alpha_jpg},
    {"large/byteDance.color.jpg", large__bytedance_color_jpg, sizeof large__bytedance_color_jpg},
    {"large/byteDance.normal.jpg", large__bytedance_normal_jpg, sizeof large__bytedance_normal_jpg},
    {"large/cerebras.alpha.jpg", large__cerebras_alpha_jpg, sizeof large__cerebras_alpha_jpg},
    {"large/cerebras.color.jpg", large__cerebras_color_jpg, sizeof large__cerebras_color_jpg},
    {"large/cerebras.normal.jpg", large__cerebras_normal_jpg, sizeof large__cerebras_normal_jpg},
    {"large/claude.alpha.jpg", large__claude_alpha_jpg, sizeof large__claude_alpha_jpg},
    {"large/claude.color.jpg", large__claude_color_jpg, sizeof large__claude_color_jpg},
    {"large/claude.normal.jpg", large__claude_normal_jpg, sizeof large__claude_normal_jpg},
    {"large/claudeCode.alpha.jpg", large__claudecode_alpha_jpg, sizeof large__claudecode_alpha_jpg},
    {"large/claudeCode.color.jpg", large__claudecode_color_jpg, sizeof large__claudecode_color_jpg},
    {"large/claudeCode.normal.jpg", large__claudecode_normal_jpg, sizeof large__claudecode_normal_jpg},
    {"large/cloudflare.alpha.jpg", large__cloudflare_alpha_jpg, sizeof large__cloudflare_alpha_jpg},
    {"large/cloudflare.color.jpg", large__cloudflare_color_jpg, sizeof large__cloudflare_color_jpg},
    {"large/cloudflare.normal.jpg", large__cloudflare_normal_jpg, sizeof large__cloudflare_normal_jpg},
    {"large/codex.alpha.jpg", large__codex_alpha_jpg, sizeof large__codex_alpha_jpg},
    {"large/codex.color.jpg", large__codex_color_jpg, sizeof large__codex_color_jpg},
    {"large/codex.normal.jpg", large__codex_normal_jpg, sizeof large__codex_normal_jpg},
    {"large/cohere.alpha.jpg", large__cohere_alpha_jpg, sizeof large__cohere_alpha_jpg},
    {"large/cohere.color.jpg", large__cohere_color_jpg, sizeof large__cohere_color_jpg},
    {"large/cohere.normal.jpg", large__cohere_normal_jpg, sizeof large__cohere_normal_jpg},
    {"large/copilot.alpha.jpg", large__copilot_alpha_jpg, sizeof large__copilot_alpha_jpg},
    {"large/copilot.color.jpg", large__copilot_color_jpg, sizeof large__copilot_color_jpg},
    {"large/copilot.normal.jpg", large__copilot_normal_jpg, sizeof large__copilot_normal_jpg},
    {"large/cursor.alpha.jpg", large__cursor_alpha_jpg, sizeof large__cursor_alpha_jpg},
    {"large/cursor.color.jpg", large__cursor_color_jpg, sizeof large__cursor_color_jpg},
    {"large/cursor.normal.jpg", large__cursor_normal_jpg, sizeof large__cursor_normal_jpg},
    {"large/deepInfra.alpha.jpg", large__deepinfra_alpha_jpg, sizeof large__deepinfra_alpha_jpg},
    {"large/deepInfra.color.jpg", large__deepinfra_color_jpg, sizeof large__deepinfra_color_jpg},
    {"large/deepInfra.normal.jpg", large__deepinfra_normal_jpg, sizeof large__deepinfra_normal_jpg},
    {"large/deepSeek.alpha.jpg", large__deepseek_alpha_jpg, sizeof large__deepseek_alpha_jpg},
    {"large/deepSeek.color.jpg", large__deepseek_color_jpg, sizeof large__deepseek_color_jpg},
    {"large/deepSeek.normal.jpg", large__deepseek_normal_jpg, sizeof large__deepseek_normal_jpg},
    {"large/fernCrane.alpha.jpg", large__ferncrane_alpha_jpg, sizeof large__ferncrane_alpha_jpg},
    {"large/fernCrane.color.jpg", large__ferncrane_color_jpg, sizeof large__ferncrane_color_jpg},
    {"large/fernCrane.normal.jpg", large__ferncrane_normal_jpg, sizeof large__ferncrane_normal_jpg},
    {"large/fernDragon.alpha.jpg", large__ferndragon_alpha_jpg, sizeof large__ferndragon_alpha_jpg},
    {"large/fernDragon.color.jpg", large__ferndragon_color_jpg, sizeof large__ferndragon_color_jpg},
    {"large/fernDragon.normal.jpg", large__ferndragon_normal_jpg, sizeof large__ferndragon_normal_jpg},
    {"large/fernHare.alpha.jpg", large__fernhare_alpha_jpg, sizeof large__fernhare_alpha_jpg},
    {"large/fernHare.color.jpg", large__fernhare_color_jpg, sizeof large__fernhare_color_jpg},
    {"large/fernHare.normal.jpg", large__fernhare_normal_jpg, sizeof large__fernhare_normal_jpg},
    {"large/fernKoi.alpha.jpg", large__fernkoi_alpha_jpg, sizeof large__fernkoi_alpha_jpg},
    {"large/fernKoi.color.jpg", large__fernkoi_color_jpg, sizeof large__fernkoi_color_jpg},
    {"large/fernKoi.normal.jpg", large__fernkoi_normal_jpg, sizeof large__fernkoi_normal_jpg},
    {"large/fernOwl.alpha.jpg", large__fernowl_alpha_jpg, sizeof large__fernowl_alpha_jpg},
    {"large/fernOwl.color.jpg", large__fernowl_color_jpg, sizeof large__fernowl_color_jpg},
    {"large/fernOwl.normal.jpg", large__fernowl_normal_jpg, sizeof large__fernowl_normal_jpg},
    {"large/fernWolf.alpha.jpg", large__fernwolf_alpha_jpg, sizeof large__fernwolf_alpha_jpg},
    {"large/fernWolf.color.jpg", large__fernwolf_color_jpg, sizeof large__fernwolf_color_jpg},
    {"large/fernWolf.normal.jpg", large__fernwolf_normal_jpg, sizeof large__fernwolf_normal_jpg},
    {"large/fireworks.alpha.jpg", large__fireworks_alpha_jpg, sizeof large__fireworks_alpha_jpg},
    {"large/fireworks.color.jpg", large__fireworks_color_jpg, sizeof large__fireworks_color_jpg},
    {"large/fireworks.normal.jpg", large__fireworks_normal_jpg, sizeof large__fireworks_normal_jpg},
    {"large/gemini.alpha.jpg", large__gemini_alpha_jpg, sizeof large__gemini_alpha_jpg},
    {"large/gemini.color.jpg", large__gemini_color_jpg, sizeof large__gemini_color_jpg},
    {"large/gemini.normal.jpg", large__gemini_normal_jpg, sizeof large__gemini_normal_jpg},
    {"large/gemma.alpha.jpg", large__gemma_alpha_jpg, sizeof large__gemma_alpha_jpg},
    {"large/gemma.color.jpg", large__gemma_color_jpg, sizeof large__gemma_color_jpg},
    {"large/gemma.normal.jpg", large__gemma_normal_jpg, sizeof large__gemma_normal_jpg},
    {"large/github.alpha.jpg", large__github_alpha_jpg, sizeof large__github_alpha_jpg},
    {"large/github.color.jpg", large__github_color_jpg, sizeof large__github_color_jpg},
    {"large/github.normal.jpg", large__github_normal_jpg, sizeof large__github_normal_jpg},
    {"large/goose.alpha.jpg", large__goose_alpha_jpg, sizeof large__goose_alpha_jpg},
    {"large/goose.color.jpg", large__goose_color_jpg, sizeof large__goose_color_jpg},
    {"large/goose.normal.jpg", large__goose_normal_jpg, sizeof large__goose_normal_jpg},
    {"large/grok.alpha.jpg", large__grok_alpha_jpg, sizeof large__grok_alpha_jpg},
    {"large/grok.color.jpg", large__grok_color_jpg, sizeof large__grok_color_jpg},
    {"large/grok.normal.jpg", large__grok_normal_jpg, sizeof large__grok_normal_jpg},
    {"large/groq.alpha.jpg", large__groq_alpha_jpg, sizeof large__groq_alpha_jpg},
    {"large/groq.color.jpg", large__groq_color_jpg, sizeof large__groq_color_jpg},
    {"large/groq.normal.jpg", large__groq_normal_jpg, sizeof large__groq_normal_jpg},
    {"large/hermes.alpha.jpg", large__hermes_alpha_jpg, sizeof large__hermes_alpha_jpg},
    {"large/hermes.color.jpg", large__hermes_color_jpg, sizeof large__hermes_color_jpg},
    {"large/hermes.normal.jpg", large__hermes_normal_jpg, sizeof large__hermes_normal_jpg},
    {"large/huggingFace.alpha.jpg", large__huggingface_alpha_jpg, sizeof large__huggingface_alpha_jpg},
    {"large/huggingFace.color.jpg", large__huggingface_color_jpg, sizeof large__huggingface_color_jpg},
    {"large/huggingFace.normal.jpg", large__huggingface_normal_jpg, sizeof large__huggingface_normal_jpg},
    {"large/hunyuan.alpha.jpg", large__hunyuan_alpha_jpg, sizeof large__hunyuan_alpha_jpg},
    {"large/hunyuan.color.jpg", large__hunyuan_color_jpg, sizeof large__hunyuan_color_jpg},
    {"large/hunyuan.normal.jpg", large__hunyuan_normal_jpg, sizeof large__hunyuan_normal_jpg},
    {"large/ibm.alpha.jpg", large__ibm_alpha_jpg, sizeof large__ibm_alpha_jpg},
    {"large/ibm.color.jpg", large__ibm_color_jpg, sizeof large__ibm_color_jpg},
    {"large/ibm.normal.jpg", large__ibm_normal_jpg, sizeof large__ibm_normal_jpg},
    {"large/inception.alpha.jpg", large__inception_alpha_jpg, sizeof large__inception_alpha_jpg},
    {"large/inception.color.jpg", large__inception_color_jpg, sizeof large__inception_color_jpg},
    {"large/inception.normal.jpg", large__inception_normal_jpg, sizeof large__inception_normal_jpg},
    {"large/indigoCrane.alpha.jpg", large__indigocrane_alpha_jpg, sizeof large__indigocrane_alpha_jpg},
    {"large/indigoCrane.color.jpg", large__indigocrane_color_jpg, sizeof large__indigocrane_color_jpg},
    {"large/indigoCrane.normal.jpg", large__indigocrane_normal_jpg, sizeof large__indigocrane_normal_jpg},
    {"large/indigoDragon.alpha.jpg", large__indigodragon_alpha_jpg, sizeof large__indigodragon_alpha_jpg},
    {"large/indigoDragon.color.jpg", large__indigodragon_color_jpg, sizeof large__indigodragon_color_jpg},
    {"large/indigoDragon.normal.jpg", large__indigodragon_normal_jpg, sizeof large__indigodragon_normal_jpg},
    {"large/indigoHare.alpha.jpg", large__indigohare_alpha_jpg, sizeof large__indigohare_alpha_jpg},
    {"large/indigoHare.color.jpg", large__indigohare_color_jpg, sizeof large__indigohare_color_jpg},
    {"large/indigoHare.normal.jpg", large__indigohare_normal_jpg, sizeof large__indigohare_normal_jpg},
    {"large/indigoKoi.alpha.jpg", large__indigokoi_alpha_jpg, sizeof large__indigokoi_alpha_jpg},
    {"large/indigoKoi.color.jpg", large__indigokoi_color_jpg, sizeof large__indigokoi_color_jpg},
    {"large/indigoKoi.normal.jpg", large__indigokoi_normal_jpg, sizeof large__indigokoi_normal_jpg},
    {"large/indigoOwl.alpha.jpg", large__indigoowl_alpha_jpg, sizeof large__indigoowl_alpha_jpg},
    {"large/indigoOwl.color.jpg", large__indigoowl_color_jpg, sizeof large__indigoowl_color_jpg},
    {"large/indigoOwl.normal.jpg", large__indigoowl_normal_jpg, sizeof large__indigoowl_normal_jpg},
    {"large/indigoWolf.alpha.jpg", large__indigowolf_alpha_jpg, sizeof large__indigowolf_alpha_jpg},
    {"large/indigoWolf.color.jpg", large__indigowolf_color_jpg, sizeof large__indigowolf_color_jpg},
    {"large/indigoWolf.normal.jpg", large__indigowolf_normal_jpg, sizeof large__indigowolf_normal_jpg},
    {"large/ivoryBishop.alpha.jpg", large__ivorybishop_alpha_jpg, sizeof large__ivorybishop_alpha_jpg},
    {"large/ivoryBishop.color.jpg", large__ivorybishop_color_jpg, sizeof large__ivorybishop_color_jpg},
    {"large/ivoryBishop.normal.jpg", large__ivorybishop_normal_jpg, sizeof large__ivorybishop_normal_jpg},
    {"large/ivoryKing.alpha.jpg", large__ivoryking_alpha_jpg, sizeof large__ivoryking_alpha_jpg},
    {"large/ivoryKing.color.jpg", large__ivoryking_color_jpg, sizeof large__ivoryking_color_jpg},
    {"large/ivoryKing.normal.jpg", large__ivoryking_normal_jpg, sizeof large__ivoryking_normal_jpg},
    {"large/ivoryKnight.alpha.jpg", large__ivoryknight_alpha_jpg, sizeof large__ivoryknight_alpha_jpg},
    {"large/ivoryKnight.color.jpg", large__ivoryknight_color_jpg, sizeof large__ivoryknight_color_jpg},
    {"large/ivoryKnight.normal.jpg", large__ivoryknight_normal_jpg, sizeof large__ivoryknight_normal_jpg},
    {"large/ivoryPawn.alpha.jpg", large__ivorypawn_alpha_jpg, sizeof large__ivorypawn_alpha_jpg},
    {"large/ivoryPawn.color.jpg", large__ivorypawn_color_jpg, sizeof large__ivorypawn_color_jpg},
    {"large/ivoryPawn.normal.jpg", large__ivorypawn_normal_jpg, sizeof large__ivorypawn_normal_jpg},
    {"large/ivoryQueen.alpha.jpg", large__ivoryqueen_alpha_jpg, sizeof large__ivoryqueen_alpha_jpg},
    {"large/ivoryQueen.color.jpg", large__ivoryqueen_color_jpg, sizeof large__ivoryqueen_color_jpg},
    {"large/ivoryQueen.normal.jpg", large__ivoryqueen_normal_jpg, sizeof large__ivoryqueen_normal_jpg},
    {"large/ivoryRook.alpha.jpg", large__ivoryrook_alpha_jpg, sizeof large__ivoryrook_alpha_jpg},
    {"large/ivoryRook.color.jpg", large__ivoryrook_color_jpg, sizeof large__ivoryrook_color_jpg},
    {"large/ivoryRook.normal.jpg", large__ivoryrook_normal_jpg, sizeof large__ivoryrook_normal_jpg},
    {"large/jadeBishop.alpha.jpg", large__jadebishop_alpha_jpg, sizeof large__jadebishop_alpha_jpg},
    {"large/jadeBishop.color.jpg", large__jadebishop_color_jpg, sizeof large__jadebishop_color_jpg},
    {"large/jadeBishop.normal.jpg", large__jadebishop_normal_jpg, sizeof large__jadebishop_normal_jpg},
    {"large/jadeKing.alpha.jpg", large__jadeking_alpha_jpg, sizeof large__jadeking_alpha_jpg},
    {"large/jadeKing.color.jpg", large__jadeking_color_jpg, sizeof large__jadeking_color_jpg},
    {"large/jadeKing.normal.jpg", large__jadeking_normal_jpg, sizeof large__jadeking_normal_jpg},
    {"large/jadeKnight.alpha.jpg", large__jadeknight_alpha_jpg, sizeof large__jadeknight_alpha_jpg},
    {"large/jadeKnight.color.jpg", large__jadeknight_color_jpg, sizeof large__jadeknight_color_jpg},
    {"large/jadeKnight.normal.jpg", large__jadeknight_normal_jpg, sizeof large__jadeknight_normal_jpg},
    {"large/jadePawn.alpha.jpg", large__jadepawn_alpha_jpg, sizeof large__jadepawn_alpha_jpg},
    {"large/jadePawn.color.jpg", large__jadepawn_color_jpg, sizeof large__jadepawn_color_jpg},
    {"large/jadePawn.normal.jpg", large__jadepawn_normal_jpg, sizeof large__jadepawn_normal_jpg},
    {"large/jadeQueen.alpha.jpg", large__jadequeen_alpha_jpg, sizeof large__jadequeen_alpha_jpg},
    {"large/jadeQueen.color.jpg", large__jadequeen_color_jpg, sizeof large__jadequeen_color_jpg},
    {"large/jadeQueen.normal.jpg", large__jadequeen_normal_jpg, sizeof large__jadequeen_normal_jpg},
    {"large/jadeRook.alpha.jpg", large__jaderook_alpha_jpg, sizeof large__jaderook_alpha_jpg},
    {"large/jadeRook.color.jpg", large__jaderook_color_jpg, sizeof large__jaderook_color_jpg},
    {"large/jadeRook.normal.jpg", large__jaderook_normal_jpg, sizeof large__jaderook_normal_jpg},
    {"large/kimi.alpha.jpg", large__kimi_alpha_jpg, sizeof large__kimi_alpha_jpg},
    {"large/kimi.color.jpg", large__kimi_color_jpg, sizeof large__kimi_color_jpg},
    {"large/kimi.normal.jpg", large__kimi_normal_jpg, sizeof large__kimi_normal_jpg},
    {"large/kiro.alpha.jpg", large__kiro_alpha_jpg, sizeof large__kiro_alpha_jpg},
    {"large/kiro.color.jpg", large__kiro_color_jpg, sizeof large__kiro_color_jpg},
    {"large/kiro.normal.jpg", large__kiro_normal_jpg, sizeof large__kiro_normal_jpg},
    {"large/ling.alpha.jpg", large__ling_alpha_jpg, sizeof large__ling_alpha_jpg},
    {"large/ling.color.jpg", large__ling_color_jpg, sizeof large__ling_color_jpg},
    {"large/ling.normal.jpg", large__ling_normal_jpg, sizeof large__ling_normal_jpg},
    {"large/liquid.alpha.jpg", large__liquid_alpha_jpg, sizeof large__liquid_alpha_jpg},
    {"large/liquid.color.jpg", large__liquid_color_jpg, sizeof large__liquid_color_jpg},
    {"large/liquid.normal.jpg", large__liquid_normal_jpg, sizeof large__liquid_normal_jpg},
    {"large/meta.alpha.jpg", large__meta_alpha_jpg, sizeof large__meta_alpha_jpg},
    {"large/meta.color.jpg", large__meta_color_jpg, sizeof large__meta_color_jpg},
    {"large/meta.normal.jpg", large__meta_normal_jpg, sizeof large__meta_normal_jpg},
    {"large/microsoft.alpha.jpg", large__microsoft_alpha_jpg, sizeof large__microsoft_alpha_jpg},
    {"large/microsoft.color.jpg", large__microsoft_color_jpg, sizeof large__microsoft_color_jpg},
    {"large/microsoft.normal.jpg", large__microsoft_normal_jpg, sizeof large__microsoft_normal_jpg},
    {"large/miniMax.alpha.jpg", large__minimax_alpha_jpg, sizeof large__minimax_alpha_jpg},
    {"large/miniMax.color.jpg", large__minimax_color_jpg, sizeof large__minimax_color_jpg},
    {"large/miniMax.normal.jpg", large__minimax_normal_jpg, sizeof large__minimax_normal_jpg},
    {"large/mistral.alpha.jpg", large__mistral_alpha_jpg, sizeof large__mistral_alpha_jpg},
    {"large/mistral.color.jpg", large__mistral_color_jpg, sizeof large__mistral_color_jpg},
    {"large/mistral.normal.jpg", large__mistral_normal_jpg, sizeof large__mistral_normal_jpg},
    {"large/moonshot.alpha.jpg", large__moonshot_alpha_jpg, sizeof large__moonshot_alpha_jpg},
    {"large/moonshot.color.jpg", large__moonshot_color_jpg, sizeof large__moonshot_color_jpg},
    {"large/moonshot.normal.jpg", large__moonshot_normal_jpg, sizeof large__moonshot_normal_jpg},
    {"large/morph.alpha.jpg", large__morph_alpha_jpg, sizeof large__morph_alpha_jpg},
    {"large/morph.color.jpg", large__morph_color_jpg, sizeof large__morph_color_jpg},
    {"large/morph.normal.jpg", large__morph_normal_jpg, sizeof large__morph_normal_jpg},
    {"large/nebius.alpha.jpg", large__nebius_alpha_jpg, sizeof large__nebius_alpha_jpg},
    {"large/nebius.color.jpg", large__nebius_color_jpg, sizeof large__nebius_color_jpg},
    {"large/nebius.normal.jpg", large__nebius_normal_jpg, sizeof large__nebius_normal_jpg},
    {"large/nous.alpha.jpg", large__nous_alpha_jpg, sizeof large__nous_alpha_jpg},
    {"large/nous.color.jpg", large__nous_color_jpg, sizeof large__nous_color_jpg},
    {"large/nous.normal.jpg", large__nous_normal_jpg, sizeof large__nous_normal_jpg},
    {"large/nova.alpha.jpg", large__nova_alpha_jpg, sizeof large__nova_alpha_jpg},
    {"large/nova.color.jpg", large__nova_color_jpg, sizeof large__nova_color_jpg},
    {"large/nova.normal.jpg", large__nova_normal_jpg, sizeof large__nova_normal_jpg},
    {"large/novita.alpha.jpg", large__novita_alpha_jpg, sizeof large__novita_alpha_jpg},
    {"large/novita.color.jpg", large__novita_color_jpg, sizeof large__novita_color_jpg},
    {"large/novita.normal.jpg", large__novita_normal_jpg, sizeof large__novita_normal_jpg},
    {"large/nvidia.alpha.jpg", large__nvidia_alpha_jpg, sizeof large__nvidia_alpha_jpg},
    {"large/nvidia.color.jpg", large__nvidia_color_jpg, sizeof large__nvidia_color_jpg},
    {"large/nvidia.normal.jpg", large__nvidia_normal_jpg, sizeof large__nvidia_normal_jpg},
    {"large/ohMyPi.alpha.jpg", large__ohmypi_alpha_jpg, sizeof large__ohmypi_alpha_jpg},
    {"large/ohMyPi.color.jpg", large__ohmypi_color_jpg, sizeof large__ohmypi_color_jpg},
    {"large/ohMyPi.normal.jpg", large__ohmypi_normal_jpg, sizeof large__ohmypi_normal_jpg},
    {"large/ollama.alpha.jpg", large__ollama_alpha_jpg, sizeof large__ollama_alpha_jpg},
    {"large/ollama.color.jpg", large__ollama_color_jpg, sizeof large__ollama_color_jpg},
    {"large/ollama.normal.jpg", large__ollama_normal_jpg, sizeof large__ollama_normal_jpg},
    {"large/onyxBishop.alpha.jpg", large__onyxbishop_alpha_jpg, sizeof large__onyxbishop_alpha_jpg},
    {"large/onyxBishop.color.jpg", large__onyxbishop_color_jpg, sizeof large__onyxbishop_color_jpg},
    {"large/onyxBishop.normal.jpg", large__onyxbishop_normal_jpg, sizeof large__onyxbishop_normal_jpg},
    {"large/onyxKing.alpha.jpg", large__onyxking_alpha_jpg, sizeof large__onyxking_alpha_jpg},
    {"large/onyxKing.color.jpg", large__onyxking_color_jpg, sizeof large__onyxking_color_jpg},
    {"large/onyxKing.normal.jpg", large__onyxking_normal_jpg, sizeof large__onyxking_normal_jpg},
    {"large/onyxKnight.alpha.jpg", large__onyxknight_alpha_jpg, sizeof large__onyxknight_alpha_jpg},
    {"large/onyxKnight.color.jpg", large__onyxknight_color_jpg, sizeof large__onyxknight_color_jpg},
    {"large/onyxKnight.normal.jpg", large__onyxknight_normal_jpg, sizeof large__onyxknight_normal_jpg},
    {"large/onyxPawn.alpha.jpg", large__onyxpawn_alpha_jpg, sizeof large__onyxpawn_alpha_jpg},
    {"large/onyxPawn.color.jpg", large__onyxpawn_color_jpg, sizeof large__onyxpawn_color_jpg},
    {"large/onyxPawn.normal.jpg", large__onyxpawn_normal_jpg, sizeof large__onyxpawn_normal_jpg},
    {"large/onyxQueen.alpha.jpg", large__onyxqueen_alpha_jpg, sizeof large__onyxqueen_alpha_jpg},
    {"large/onyxQueen.color.jpg", large__onyxqueen_color_jpg, sizeof large__onyxqueen_color_jpg},
    {"large/onyxQueen.normal.jpg", large__onyxqueen_normal_jpg, sizeof large__onyxqueen_normal_jpg},
    {"large/onyxRook.alpha.jpg", large__onyxrook_alpha_jpg, sizeof large__onyxrook_alpha_jpg},
    {"large/onyxRook.color.jpg", large__onyxrook_color_jpg, sizeof large__onyxrook_color_jpg},
    {"large/onyxRook.normal.jpg", large__onyxrook_normal_jpg, sizeof large__onyxrook_normal_jpg},
    {"large/openAI.alpha.jpg", large__openai_alpha_jpg, sizeof large__openai_alpha_jpg},
    {"large/openAI.color.jpg", large__openai_color_jpg, sizeof large__openai_color_jpg},
    {"large/openAI.normal.jpg", large__openai_normal_jpg, sizeof large__openai_normal_jpg},
    {"large/openCode.alpha.jpg", large__opencode_alpha_jpg, sizeof large__opencode_alpha_jpg},
    {"large/openCode.color.jpg", large__opencode_color_jpg, sizeof large__opencode_color_jpg},
    {"large/openCode.normal.jpg", large__opencode_normal_jpg, sizeof large__opencode_normal_jpg},
    {"large/openRouter.alpha.jpg", large__openrouter_alpha_jpg, sizeof large__openrouter_alpha_jpg},
    {"large/openRouter.color.jpg", large__openrouter_color_jpg, sizeof large__openrouter_color_jpg},
    {"large/openRouter.normal.jpg", large__openrouter_normal_jpg, sizeof large__openrouter_normal_jpg},
    {"large/perceptron.alpha.jpg", large__perceptron_alpha_jpg, sizeof large__perceptron_alpha_jpg},
    {"large/perceptron.color.jpg", large__perceptron_color_jpg, sizeof large__perceptron_color_jpg},
    {"large/perceptron.normal.jpg", large__perceptron_normal_jpg, sizeof large__perceptron_normal_jpg},
    {"large/perplexity.alpha.jpg", large__perplexity_alpha_jpg, sizeof large__perplexity_alpha_jpg},
    {"large/perplexity.color.jpg", large__perplexity_color_jpg, sizeof large__perplexity_color_jpg},
    {"large/perplexity.normal.jpg", large__perplexity_normal_jpg, sizeof large__perplexity_normal_jpg},
    {"large/qwen.alpha.jpg", large__qwen_alpha_jpg, sizeof large__qwen_alpha_jpg},
    {"large/qwen.color.jpg", large__qwen_color_jpg, sizeof large__qwen_color_jpg},
    {"large/qwen.normal.jpg", large__qwen_normal_jpg, sizeof large__qwen_normal_jpg},
    {"large/reflection.alpha.jpg", large__reflection_alpha_jpg, sizeof large__reflection_alpha_jpg},
    {"large/reflection.color.jpg", large__reflection_color_jpg, sizeof large__reflection_color_jpg},
    {"large/reflection.normal.jpg", large__reflection_normal_jpg, sizeof large__reflection_normal_jpg},
    {"large/reka.alpha.jpg", large__reka_alpha_jpg, sizeof large__reka_alpha_jpg},
    {"large/reka.color.jpg", large__reka_color_jpg, sizeof large__reka_color_jpg},
    {"large/reka.normal.jpg", large__reka_normal_jpg, sizeof large__reka_normal_jpg},
    {"large/relace.alpha.jpg", large__relace_alpha_jpg, sizeof large__relace_alpha_jpg},
    {"large/relace.color.jpg", large__relace_color_jpg, sizeof large__relace_color_jpg},
    {"large/relace.normal.jpg", large__relace_normal_jpg, sizeof large__relace_normal_jpg},
    {"large/roseCrane.alpha.jpg", large__rosecrane_alpha_jpg, sizeof large__rosecrane_alpha_jpg},
    {"large/roseCrane.color.jpg", large__rosecrane_color_jpg, sizeof large__rosecrane_color_jpg},
    {"large/roseCrane.normal.jpg", large__rosecrane_normal_jpg, sizeof large__rosecrane_normal_jpg},
    {"large/roseDragon.alpha.jpg", large__rosedragon_alpha_jpg, sizeof large__rosedragon_alpha_jpg},
    {"large/roseDragon.color.jpg", large__rosedragon_color_jpg, sizeof large__rosedragon_color_jpg},
    {"large/roseDragon.normal.jpg", large__rosedragon_normal_jpg, sizeof large__rosedragon_normal_jpg},
    {"large/roseHare.alpha.jpg", large__rosehare_alpha_jpg, sizeof large__rosehare_alpha_jpg},
    {"large/roseHare.color.jpg", large__rosehare_color_jpg, sizeof large__rosehare_color_jpg},
    {"large/roseHare.normal.jpg", large__rosehare_normal_jpg, sizeof large__rosehare_normal_jpg},
    {"large/roseKoi.alpha.jpg", large__rosekoi_alpha_jpg, sizeof large__rosekoi_alpha_jpg},
    {"large/roseKoi.color.jpg", large__rosekoi_color_jpg, sizeof large__rosekoi_color_jpg},
    {"large/roseKoi.normal.jpg", large__rosekoi_normal_jpg, sizeof large__rosekoi_normal_jpg},
    {"large/roseOwl.alpha.jpg", large__roseowl_alpha_jpg, sizeof large__roseowl_alpha_jpg},
    {"large/roseOwl.color.jpg", large__roseowl_color_jpg, sizeof large__roseowl_color_jpg},
    {"large/roseOwl.normal.jpg", large__roseowl_normal_jpg, sizeof large__roseowl_normal_jpg},
    {"large/roseWolf.alpha.jpg", large__rosewolf_alpha_jpg, sizeof large__rosewolf_alpha_jpg},
    {"large/roseWolf.color.jpg", large__rosewolf_color_jpg, sizeof large__rosewolf_color_jpg},
    {"large/roseWolf.normal.jpg", large__rosewolf_normal_jpg, sizeof large__rosewolf_normal_jpg},
    {"large/rubyBishop.alpha.jpg", large__rubybishop_alpha_jpg, sizeof large__rubybishop_alpha_jpg},
    {"large/rubyBishop.color.jpg", large__rubybishop_color_jpg, sizeof large__rubybishop_color_jpg},
    {"large/rubyBishop.normal.jpg", large__rubybishop_normal_jpg, sizeof large__rubybishop_normal_jpg},
    {"large/rubyKing.alpha.jpg", large__rubyking_alpha_jpg, sizeof large__rubyking_alpha_jpg},
    {"large/rubyKing.color.jpg", large__rubyking_color_jpg, sizeof large__rubyking_color_jpg},
    {"large/rubyKing.normal.jpg", large__rubyking_normal_jpg, sizeof large__rubyking_normal_jpg},
    {"large/rubyKnight.alpha.jpg", large__rubyknight_alpha_jpg, sizeof large__rubyknight_alpha_jpg},
    {"large/rubyKnight.color.jpg", large__rubyknight_color_jpg, sizeof large__rubyknight_color_jpg},
    {"large/rubyKnight.normal.jpg", large__rubyknight_normal_jpg, sizeof large__rubyknight_normal_jpg},
    {"large/rubyPawn.alpha.jpg", large__rubypawn_alpha_jpg, sizeof large__rubypawn_alpha_jpg},
    {"large/rubyPawn.color.jpg", large__rubypawn_color_jpg, sizeof large__rubypawn_color_jpg},
    {"large/rubyPawn.normal.jpg", large__rubypawn_normal_jpg, sizeof large__rubypawn_normal_jpg},
    {"large/rubyQueen.alpha.jpg", large__rubyqueen_alpha_jpg, sizeof large__rubyqueen_alpha_jpg},
    {"large/rubyQueen.color.jpg", large__rubyqueen_color_jpg, sizeof large__rubyqueen_color_jpg},
    {"large/rubyQueen.normal.jpg", large__rubyqueen_normal_jpg, sizeof large__rubyqueen_normal_jpg},
    {"large/rubyRook.alpha.jpg", large__rubyrook_alpha_jpg, sizeof large__rubyrook_alpha_jpg},
    {"large/rubyRook.color.jpg", large__rubyrook_color_jpg, sizeof large__rubyrook_color_jpg},
    {"large/rubyRook.normal.jpg", large__rubyrook_normal_jpg, sizeof large__rubyrook_normal_jpg},
    {"large/sakana.alpha.jpg", large__sakana_alpha_jpg, sizeof large__sakana_alpha_jpg},
    {"large/sakana.color.jpg", large__sakana_color_jpg, sizeof large__sakana_color_jpg},
    {"large/sakana.normal.jpg", large__sakana_normal_jpg, sizeof large__sakana_normal_jpg},
    {"large/snowCrane.alpha.jpg", large__snowcrane_alpha_jpg, sizeof large__snowcrane_alpha_jpg},
    {"large/snowCrane.color.jpg", large__snowcrane_color_jpg, sizeof large__snowcrane_color_jpg},
    {"large/snowCrane.normal.jpg", large__snowcrane_normal_jpg, sizeof large__snowcrane_normal_jpg},
    {"large/snowDragon.alpha.jpg", large__snowdragon_alpha_jpg, sizeof large__snowdragon_alpha_jpg},
    {"large/snowDragon.color.jpg", large__snowdragon_color_jpg, sizeof large__snowdragon_color_jpg},
    {"large/snowDragon.normal.jpg", large__snowdragon_normal_jpg, sizeof large__snowdragon_normal_jpg},
    {"large/snowHare.alpha.jpg", large__snowhare_alpha_jpg, sizeof large__snowhare_alpha_jpg},
    {"large/snowHare.color.jpg", large__snowhare_color_jpg, sizeof large__snowhare_color_jpg},
    {"large/snowHare.normal.jpg", large__snowhare_normal_jpg, sizeof large__snowhare_normal_jpg},
    {"large/snowKoi.alpha.jpg", large__snowkoi_alpha_jpg, sizeof large__snowkoi_alpha_jpg},
    {"large/snowKoi.color.jpg", large__snowkoi_color_jpg, sizeof large__snowkoi_color_jpg},
    {"large/snowKoi.normal.jpg", large__snowkoi_normal_jpg, sizeof large__snowkoi_normal_jpg},
    {"large/snowOwl.alpha.jpg", large__snowowl_alpha_jpg, sizeof large__snowowl_alpha_jpg},
    {"large/snowOwl.color.jpg", large__snowowl_color_jpg, sizeof large__snowowl_color_jpg},
    {"large/snowOwl.normal.jpg", large__snowowl_normal_jpg, sizeof large__snowowl_normal_jpg},
    {"large/snowWolf.alpha.jpg", large__snowwolf_alpha_jpg, sizeof large__snowwolf_alpha_jpg},
    {"large/snowWolf.color.jpg", large__snowwolf_color_jpg, sizeof large__snowwolf_color_jpg},
    {"large/snowWolf.normal.jpg", large__snowwolf_normal_jpg, sizeof large__snowwolf_normal_jpg},
    {"large/starBlackBishop.alpha.jpg", large__starblackbishop_alpha_jpg, sizeof large__starblackbishop_alpha_jpg},
    {"large/starBlackBishop.color.jpg", large__starblackbishop_color_jpg, sizeof large__starblackbishop_color_jpg},
    {"large/starBlackBishop.normal.jpg", large__starblackbishop_normal_jpg, sizeof large__starblackbishop_normal_jpg},
    {"large/starBlackKing.alpha.jpg", large__starblackking_alpha_jpg, sizeof large__starblackking_alpha_jpg},
    {"large/starBlackKing.color.jpg", large__starblackking_color_jpg, sizeof large__starblackking_color_jpg},
    {"large/starBlackKing.normal.jpg", large__starblackking_normal_jpg, sizeof large__starblackking_normal_jpg},
    {"large/starBlackKnight.alpha.jpg", large__starblackknight_alpha_jpg, sizeof large__starblackknight_alpha_jpg},
    {"large/starBlackKnight.color.jpg", large__starblackknight_color_jpg, sizeof large__starblackknight_color_jpg},
    {"large/starBlackKnight.normal.jpg", large__starblackknight_normal_jpg, sizeof large__starblackknight_normal_jpg},
    {"large/starBlackPawn.alpha.jpg", large__starblackpawn_alpha_jpg, sizeof large__starblackpawn_alpha_jpg},
    {"large/starBlackPawn.color.jpg", large__starblackpawn_color_jpg, sizeof large__starblackpawn_color_jpg},
    {"large/starBlackPawn.normal.jpg", large__starblackpawn_normal_jpg, sizeof large__starblackpawn_normal_jpg},
    {"large/starBlackQueen.alpha.jpg", large__starblackqueen_alpha_jpg, sizeof large__starblackqueen_alpha_jpg},
    {"large/starBlackQueen.color.jpg", large__starblackqueen_color_jpg, sizeof large__starblackqueen_color_jpg},
    {"large/starBlackQueen.normal.jpg", large__starblackqueen_normal_jpg, sizeof large__starblackqueen_normal_jpg},
    {"large/starBlackRook.alpha.jpg", large__starblackrook_alpha_jpg, sizeof large__starblackrook_alpha_jpg},
    {"large/starBlackRook.color.jpg", large__starblackrook_color_jpg, sizeof large__starblackrook_color_jpg},
    {"large/starBlackRook.normal.jpg", large__starblackrook_normal_jpg, sizeof large__starblackrook_normal_jpg},
    {"large/starGreenBishop.alpha.jpg", large__stargreenbishop_alpha_jpg, sizeof large__stargreenbishop_alpha_jpg},
    {"large/starGreenBishop.color.jpg", large__stargreenbishop_color_jpg, sizeof large__stargreenbishop_color_jpg},
    {"large/starGreenBishop.normal.jpg", large__stargreenbishop_normal_jpg, sizeof large__stargreenbishop_normal_jpg},
    {"large/starGreenKing.alpha.jpg", large__stargreenking_alpha_jpg, sizeof large__stargreenking_alpha_jpg},
    {"large/starGreenKing.color.jpg", large__stargreenking_color_jpg, sizeof large__stargreenking_color_jpg},
    {"large/starGreenKing.normal.jpg", large__stargreenking_normal_jpg, sizeof large__stargreenking_normal_jpg},
    {"large/starGreenKnight.alpha.jpg", large__stargreenknight_alpha_jpg, sizeof large__stargreenknight_alpha_jpg},
    {"large/starGreenKnight.color.jpg", large__stargreenknight_color_jpg, sizeof large__stargreenknight_color_jpg},
    {"large/starGreenKnight.normal.jpg", large__stargreenknight_normal_jpg, sizeof large__stargreenknight_normal_jpg},
    {"large/starGreenPawn.alpha.jpg", large__stargreenpawn_alpha_jpg, sizeof large__stargreenpawn_alpha_jpg},
    {"large/starGreenPawn.color.jpg", large__stargreenpawn_color_jpg, sizeof large__stargreenpawn_color_jpg},
    {"large/starGreenPawn.normal.jpg", large__stargreenpawn_normal_jpg, sizeof large__stargreenpawn_normal_jpg},
    {"large/starGreenQueen.alpha.jpg", large__stargreenqueen_alpha_jpg, sizeof large__stargreenqueen_alpha_jpg},
    {"large/starGreenQueen.color.jpg", large__stargreenqueen_color_jpg, sizeof large__stargreenqueen_color_jpg},
    {"large/starGreenQueen.normal.jpg", large__stargreenqueen_normal_jpg, sizeof large__stargreenqueen_normal_jpg},
    {"large/starGreenRook.alpha.jpg", large__stargreenrook_alpha_jpg, sizeof large__stargreenrook_alpha_jpg},
    {"large/starGreenRook.color.jpg", large__stargreenrook_color_jpg, sizeof large__stargreenrook_color_jpg},
    {"large/starGreenRook.normal.jpg", large__stargreenrook_normal_jpg, sizeof large__stargreenrook_normal_jpg},
    {"large/starRedBishop.alpha.jpg", large__starredbishop_alpha_jpg, sizeof large__starredbishop_alpha_jpg},
    {"large/starRedBishop.color.jpg", large__starredbishop_color_jpg, sizeof large__starredbishop_color_jpg},
    {"large/starRedBishop.normal.jpg", large__starredbishop_normal_jpg, sizeof large__starredbishop_normal_jpg},
    {"large/starRedKing.alpha.jpg", large__starredking_alpha_jpg, sizeof large__starredking_alpha_jpg},
    {"large/starRedKing.color.jpg", large__starredking_color_jpg, sizeof large__starredking_color_jpg},
    {"large/starRedKing.normal.jpg", large__starredking_normal_jpg, sizeof large__starredking_normal_jpg},
    {"large/starRedKnight.alpha.jpg", large__starredknight_alpha_jpg, sizeof large__starredknight_alpha_jpg},
    {"large/starRedKnight.color.jpg", large__starredknight_color_jpg, sizeof large__starredknight_color_jpg},
    {"large/starRedKnight.normal.jpg", large__starredknight_normal_jpg, sizeof large__starredknight_normal_jpg},
    {"large/starRedPawn.alpha.jpg", large__starredpawn_alpha_jpg, sizeof large__starredpawn_alpha_jpg},
    {"large/starRedPawn.color.jpg", large__starredpawn_color_jpg, sizeof large__starredpawn_color_jpg},
    {"large/starRedPawn.normal.jpg", large__starredpawn_normal_jpg, sizeof large__starredpawn_normal_jpg},
    {"large/starRedQueen.alpha.jpg", large__starredqueen_alpha_jpg, sizeof large__starredqueen_alpha_jpg},
    {"large/starRedQueen.color.jpg", large__starredqueen_color_jpg, sizeof large__starredqueen_color_jpg},
    {"large/starRedQueen.normal.jpg", large__starredqueen_normal_jpg, sizeof large__starredqueen_normal_jpg},
    {"large/starRedRook.alpha.jpg", large__starredrook_alpha_jpg, sizeof large__starredrook_alpha_jpg},
    {"large/starRedRook.color.jpg", large__starredrook_color_jpg, sizeof large__starredrook_color_jpg},
    {"large/starRedRook.normal.jpg", large__starredrook_normal_jpg, sizeof large__starredrook_normal_jpg},
    {"large/starWhiteBishop.alpha.jpg", large__starwhitebishop_alpha_jpg, sizeof large__starwhitebishop_alpha_jpg},
    {"large/starWhiteBishop.color.jpg", large__starwhitebishop_color_jpg, sizeof large__starwhitebishop_color_jpg},
    {"large/starWhiteBishop.normal.jpg", large__starwhitebishop_normal_jpg, sizeof large__starwhitebishop_normal_jpg},
    {"large/starWhiteKing.alpha.jpg", large__starwhiteking_alpha_jpg, sizeof large__starwhiteking_alpha_jpg},
    {"large/starWhiteKing.color.jpg", large__starwhiteking_color_jpg, sizeof large__starwhiteking_color_jpg},
    {"large/starWhiteKing.normal.jpg", large__starwhiteking_normal_jpg, sizeof large__starwhiteking_normal_jpg},
    {"large/starWhiteKnight.alpha.jpg", large__starwhiteknight_alpha_jpg, sizeof large__starwhiteknight_alpha_jpg},
    {"large/starWhiteKnight.color.jpg", large__starwhiteknight_color_jpg, sizeof large__starwhiteknight_color_jpg},
    {"large/starWhiteKnight.normal.jpg", large__starwhiteknight_normal_jpg, sizeof large__starwhiteknight_normal_jpg},
    {"large/starWhitePawn.alpha.jpg", large__starwhitepawn_alpha_jpg, sizeof large__starwhitepawn_alpha_jpg},
    {"large/starWhitePawn.color.jpg", large__starwhitepawn_color_jpg, sizeof large__starwhitepawn_color_jpg},
    {"large/starWhitePawn.normal.jpg", large__starwhitepawn_normal_jpg, sizeof large__starwhitepawn_normal_jpg},
    {"large/starWhiteQueen.alpha.jpg", large__starwhitequeen_alpha_jpg, sizeof large__starwhitequeen_alpha_jpg},
    {"large/starWhiteQueen.color.jpg", large__starwhitequeen_color_jpg, sizeof large__starwhitequeen_color_jpg},
    {"large/starWhiteQueen.normal.jpg", large__starwhitequeen_normal_jpg, sizeof large__starwhitequeen_normal_jpg},
    {"large/starWhiteRook.alpha.jpg", large__starwhiterook_alpha_jpg, sizeof large__starwhiterook_alpha_jpg},
    {"large/starWhiteRook.color.jpg", large__starwhiterook_color_jpg, sizeof large__starwhiterook_color_jpg},
    {"large/starWhiteRook.normal.jpg", large__starwhiterook_normal_jpg, sizeof large__starwhiterook_normal_jpg},
    {"large/stepFun.alpha.jpg", large__stepfun_alpha_jpg, sizeof large__stepfun_alpha_jpg},
    {"large/stepFun.color.jpg", large__stepfun_color_jpg, sizeof large__stepfun_color_jpg},
    {"large/stepFun.normal.jpg", large__stepfun_normal_jpg, sizeof large__stepfun_normal_jpg},
    {"large/together.alpha.jpg", large__together_alpha_jpg, sizeof large__together_alpha_jpg},
    {"large/together.color.jpg", large__together_color_jpg, sizeof large__together_color_jpg},
    {"large/together.normal.jpg", large__together_normal_jpg, sizeof large__together_normal_jpg},
    {"large/upstage.alpha.jpg", large__upstage_alpha_jpg, sizeof large__upstage_alpha_jpg},
    {"large/upstage.color.jpg", large__upstage_color_jpg, sizeof large__upstage_color_jpg},
    {"large/upstage.normal.jpg", large__upstage_normal_jpg, sizeof large__upstage_normal_jpg},
    {"large/vercel.alpha.jpg", large__vercel_alpha_jpg, sizeof large__vercel_alpha_jpg},
    {"large/vercel.color.jpg", large__vercel_color_jpg, sizeof large__vercel_color_jpg},
    {"large/vercel.normal.jpg", large__vercel_normal_jpg, sizeof large__vercel_normal_jpg},
    {"large/vertexAI.alpha.jpg", large__vertexai_alpha_jpg, sizeof large__vertexai_alpha_jpg},
    {"large/vertexAI.color.jpg", large__vertexai_color_jpg, sizeof large__vertexai_color_jpg},
    {"large/vertexAI.normal.jpg", large__vertexai_normal_jpg, sizeof large__vertexai_normal_jpg},
    {"large/xAI.alpha.jpg", large__xai_alpha_jpg, sizeof large__xai_alpha_jpg},
    {"large/xAI.color.jpg", large__xai_color_jpg, sizeof large__xai_color_jpg},
    {"large/xAI.normal.jpg", large__xai_normal_jpg, sizeof large__xai_normal_jpg},
    {"large/xiaomi.alpha.jpg", large__xiaomi_alpha_jpg, sizeof large__xiaomi_alpha_jpg},
    {"large/xiaomi.color.jpg", large__xiaomi_color_jpg, sizeof large__xiaomi_color_jpg},
    {"large/xiaomi.normal.jpg", large__xiaomi_normal_jpg, sizeof large__xiaomi_normal_jpg},
    {"large/zai.alpha.jpg", large__zai_alpha_jpg, sizeof large__zai_alpha_jpg},
    {"large/zai.color.jpg", large__zai_color_jpg, sizeof large__zai_color_jpg},
    {"large/zai.normal.jpg", large__zai_normal_jpg, sizeof large__zai_normal_jpg},
};

const TSCastShelf ts_cast_large = {files, sizeof files / sizeof *files};
