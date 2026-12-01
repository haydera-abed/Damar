// GZH_PORT: Android entry point. SDL's activity loads the native libraries and calls
// SDL_main (platform/sdl_main.cpp); the game data is read from
// <external app files>/game unless a -gamedir argument is given.
package com.damar.generalszh;

import org.libsdl.app.SDLActivity;

public class GameActivity extends SDLActivity {
    @Override
    protected String[] getLibraries() {
        // Load order matters: each library's dependencies first.
        return new String[] { "SDL2", "dxvk_d3d9", "dxvk_d3d8", "main" };
    }
}
