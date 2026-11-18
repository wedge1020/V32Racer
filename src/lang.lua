-- ============================================================================
-- LANGUAGE
--
-- Every player-visible string except the course names (proper names) lives
-- here, in three parallel tables (LS0 English, LS1 Spanish, LS2 French) that
-- are filled once at start-up.  Each string has an id, a plain global named
-- S_<WHAT> assigned by Lang.def():
--
--     print(x, y, T(S_PLAY))
--
-- T(id) is a table lookup: it never builds a string, so it is safe to call
-- every frame (v32lua never frees strings).  Rule for callers: NEVER
-- concatenate a translated string at run time -- give each phrase its own id.
-- Ids that come in runs (S_BLURB + course, S_PLACE + n, S_DIFF + d, ...) are
-- defined back to back so the first id plus an index is the id.
--
-- LANG is the current language (0 EN, 1 ES, 2 FR); it is chosen on the title
-- screen and saved on the memory card (MC_LANG).
--
-- Accents: the BIOS font is Windows-1252 for codes 128..255 (see the v32lua
-- API doc, kbd.glyph), so a letter like n-tilde is the single byte 0xF1.  The
-- v32lua lexer reads "\xHH" escapes, which is how they are written below:
--     \xE0 a-grave   \xE1 a-acute   \xE7 c-cedilla  \xE8 e-grave  \xE9 e-acute
--     \xED i-acute   \xF1 n-tilde   \xF3 o-acute    \xBA o-ordinal
--     \xC1 A-acute   \xC9 E-acute   \xCA E-circumflex \xCD I-acute
-- Always exactly two hex digits.  One byte = one 10 px cell, so #s is the
-- width in cells (Hud.center and tools/preview/selcheck.lua rely on that).
-- ============================================================================

Lang = {}

LANG = 0
LANG_COUNT = 3

LS0 = {}
LS1 = {}
LS2 = {}
LS_N = 0

LANG_NAME = {}            -- each language's own name, shown on the title (not translated)
LANG_NAME[0] = "English"
LANG_NAME[1] = "Espa\xF1ol"
LANG_NAME[2] = "Fran\xE7ais"

function Lang.def(en, es, fr)
    local id = LS_N
    LS0[id] = en
    LS1[id] = es
    LS2[id] = fr
    LS_N = id + 1
    return id
end

function Lang.s(id)
    if LANG == 1 then return LS1[id] end
    if LANG == 2 then return LS2[id] end
    return LS0[id]
end

function T(id)
    if LANG == 1 then return LS1[id] end
    if LANG == 2 then return LS2[id] end
    return LS0[id]
end

-- ---------------------------------------------------------------------------
-- Title screen
-- ---------------------------------------------------------------------------
S_TAGLINE   = Lang.def("BANK  BOOST  BARREL-ROLL", "INCLINA  TURBO  BARRIL", "INCLINE  BOOST  TONNEAU")
S_PLAY      = Lang.def("PLAY", "JUGAR", "JOUER")
S_LANGUAGE  = Lang.def("LANGUAGE", "IDIOMA", "LANGUE")
S_DIFFICULTY = Lang.def("DIFFICULTY", "DIFICULTAD", "DIFFICULT\xC9")
S_SETTINGS  = Lang.def("SETTINGS", "AJUSTES", "R\xC9GLAGES")
S_TITLE_HELP = Lang.def("UP/DOWN  LEFT/RIGHT CHANGE  A SELECT", "ARRIBA/ABAJO  IZQ/DER CAMBIAR  A ELEGIR", "HAUT/BAS  GAUCHE/DROITE CHANGER  A VALIDER")
S_CONTROLS  = Lang.def("D-PAD STEER  A GAS  B BRAKE  L/R BANK", "CRUCETA GIRA  A ACELERA  B FRENA  L/R INCLINA", "CROIX DIRIGE  A GAZ  B FREIN  L/R INCLINE")

-- difficulty names (S_DIFF + 0..3)
S_DIFF      = Lang.def("EASY", "F\xC1CIL", "FACILE")
Lang.def("MEDIUM", "MEDIO", "MOYEN")
Lang.def("HARD", "DIF\xCDCIL", "DIFFICILE")
Lang.def("CHALLENGING", "DESAFIANTE", "EXTR\xCAME")

-- ---------------------------------------------------------------------------
-- Course select
-- ---------------------------------------------------------------------------
S_SELECT    = Lang.def("SELECT COURSE", "ELEGIR CIRCUITO", "CHOISIR UN CIRCUIT")
S_SEL_HELP  = Lang.def("UP/DOWN COURSE  A START  B BACK", "ARRIBA/ABAJO CIRCUITO  A INICIAR  B VOLVER", "HAUT/BAS CIRCUIT  A DEPART  B RETOUR")
S_BEST      = Lang.def("BEST", "MEJOR", "RECORD")        -- best race time on the select list

-- course blurbs (S_BLURB + course); the courses' names stay as they are
S_BLURB     = Lang.def("- gentle banked curves",
                       "- curvas suaves con peralte",
                       "- doux virages inclin\xE9s")
Lang.def("- hills and long banks",
         "- colinas y largos peraltes",
         "- collines et longs virages inclin\xE9s")
Lang.def("- steep banks, tight turns",
         "- peraltes fuertes y curvas cerradas",
         "- fortes inclinaisons, virages serr\xE9s")
Lang.def("- the road rolls, even on the straights",
         "- la pista se retuerce, incluso en las rectas",
         "- la route se tord, m\xEAme en ligne droite")
Lang.def("- underwater swells and sweeping bends",
         "- oleaje submarino y amplias curvas",
         "- houle sous-marine et grandes courbes")
Lang.def("- deep space, barrel rolls",
         "- espacio profundo, giros de barril",
         "- espace profond, tonneaux")
Lang.def("- cows, hay and gentle hills",
         "- vacas, heno y colinas suaves",
         "- vaches, foin et douces collines")
Lang.def("- a space battle and a spiral dive",
         "- batalla espacial y picado en espiral",
         "- bataille spatiale et piqu\xE9 en spirale")

-- ---------------------------------------------------------------------------
-- Race HUD
-- ---------------------------------------------------------------------------
S_POS       = Lang.def("POS", "POS", "POS")
S_LAP       = Lang.def("LAP", "VUELTA", "TOUR")
S_TIME      = Lang.def("TIME", "TIEMPO", "TEMPS")
S_BESTLAP   = Lang.def("BEST", "MEJOR", "REC.")          -- best lap in the top bar
S_KMH       = Lang.def("KM/H", "KM/H", "KM/H")
S_BOOST     = Lang.def("BOOST", "TURBO", "BOOST")
S_BANK      = Lang.def("BANK", "INCLIN.", "INCLIN.")
S_LEFT      = Lang.def("L", "I", "G")
S_RIGHT     = Lang.def("R", "D", "D")
S_CRASH     = Lang.def("CRASH", "CHOQUE", "CHOC")
S_AUTOQ     = Lang.def("AUTO QUALITY", "CALIDAD AUTO", "QUALIT\xC9 AUTO")

-- ---------------------------------------------------------------------------
-- Results
-- ---------------------------------------------------------------------------
S_COMPLETE  = Lang.def("RACE COMPLETE", "CARRERA TERMINADA", "COURSE TERMIN\xC9E")
S_RBESTLAP  = Lang.def("BEST LAP", "MEJOR VUELTA", "MEILLEUR TOUR")
S_RECORD    = Lang.def("NEW COURSE RECORD", "NUEVO R\xC9CORD DEL CIRCUITO", "NOUVEAU RECORD DU CIRCUIT")
S_PRESS_A   = Lang.def("PRESS A", "PULSA A", "APPUYEZ SUR A")

-- finishing places (S_PLACE + 0..7)
S_PLACE     = Lang.def("1ST", "1\xBA", "1ER")
Lang.def("2ND", "2\xBA", "2E")
Lang.def("3RD", "3\xBA", "3E")
Lang.def("4TH", "4\xBA", "4E")
Lang.def("5TH", "5\xBA", "5E")
Lang.def("6TH", "6\xBA", "6E")
Lang.def("7TH", "7\xBA", "7E")
Lang.def("8TH", "8\xBA", "8E")

-- ---------------------------------------------------------------------------
-- Pause / settings menu
-- ---------------------------------------------------------------------------
S_PAUSED    = Lang.def("PAUSED", "PAUSA", "PAUSE")
S_RESUME    = Lang.def("RESUME", "CONTINUAR", "REPRENDRE")
S_BACK      = Lang.def("BACK", "VOLVER", "RETOUR")
S_MUSICVOL  = Lang.def("MUSIC VOLUME", "VOLUMEN M\xDASICA", "VOLUME MUSIQUE")
S_SFXVOL    = Lang.def("EFFECTS VOLUME", "VOLUMEN EFECTOS", "VOLUME EFFETS")
S_QUALITY   = Lang.def("QUALITY", "CALIDAD", "QUALIT\xC9")
S_Q_HIGH    = Lang.def("HIGH", "ALTA", "HAUTE")
S_Q_MED     = Lang.def("MEDIUM", "MEDIA", "MOYENNE")
S_Q_LOW     = Lang.def("LOW", "BAJA", "BASSE")
S_BANKDIR   = Lang.def("BANK DIRECTION", "SENTIDO INCLINACI\xD3N", "SENS D'INCLINAISON")
S_NORMAL    = Lang.def("NORMAL", "NORMAL", "NORMAL")
S_FLIPPED   = Lang.def("FLIPPED", "INVERTIDO", "INVERS\xC9")
S_BLUR      = Lang.def("BOOST BLUR", "BORROSO TURBO", "FLOU TURBO")
S_BL_OFF    = Lang.def("OFF", "NO", "NON")
S_BL_LOW    = Lang.def("LOW", "BAJO", "FAIBLE")
S_BL_MED    = Lang.def("MEDIUM", "MEDIO", "MOYEN")
S_BL_HIGH   = Lang.def("STRONG", "FUERTE", "FORT")
S_RESET     = Lang.def("RESET RECORDS", "BORRAR R\xC9CORDS", "EFFACER RECORDS")
S_RESET_SURE = Lang.def("PRESS A AGAIN", "PULSA A DE NUEVO", "A DE NOUVEAU")
S_RESET_DONE = Lang.def("CLEARED", "BORRADOS", "EFFACES")
S_QUIT      = Lang.def("QUIT TO MENU", "SALIR AL MEN\xDA", "QUITTER AU MENU")
S_BANK_HELP = Lang.def("IF THE ROAD LEANS OUT OF A TURN, FLIP BANK DIRECTION",
                       "SI LA PISTA SE INCLINA AL REV\xC9S, INVIERTE EL SENTIDO",
                       "SI LA ROUTE PENCHE A L'ENVERS, INVERSEZ LE SENS")
