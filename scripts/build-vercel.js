'use strict';

const fs = require('node:fs/promises');
const path = require('node:path');

const projectRoot = path.resolve(__dirname, '..');
const outputDirectory = path.join(projectRoot, 'dist');

function requiredEnvironmentVariable(name) {
    const value = process.env[name]?.trim();
    if (!value) {
        throw new Error(`Missing required Vercel environment variable: ${name}`);
    }
    return value;
}

function validateSupabaseUrl(value) {
    let url;
    try {
        url = new URL(value);
    } catch {
        throw new Error('SUPABASE_URL must be a valid HTTPS project URL.');
    }
    if (url.protocol !== 'https:' || url.pathname !== '/' || url.search || url.hash) {
        throw new Error('SUPABASE_URL must be the HTTPS project root, without /rest/v1.');
    }
    return url.origin;
}

function validatePublicKey(value) {
    if (value.startsWith('sb_secret_')) {
        throw new Error('SUPABASE_ANON_KEY must be a publishable/anon key, never a secret key.');
    }

    const parts = value.split('.');
    if (parts.length === 3) {
        let payload;
        try {
            payload = JSON.parse(Buffer.from(parts[1], 'base64url').toString('utf8'));
        } catch {
            throw new Error('SUPABASE_ANON_KEY is not a valid publishable/anon key.');
        }
        if (payload.role !== 'anon') {
            throw new Error('SUPABASE_ANON_KEY must have the anon role, not a privileged role.');
        }
    } else if (!value.startsWith('sb_publishable_')) {
        throw new Error('SUPABASE_ANON_KEY must be a Supabase publishable key or legacy anon JWT.');
    }

    return value;
}

async function build() {
    const config = {
        url: validateSupabaseUrl(requiredEnvironmentVariable('SUPABASE_URL')),
        anonKey: validatePublicKey(requiredEnvironmentVariable('SUPABASE_ANON_KEY'))
    };

    await fs.mkdir(outputDirectory, { recursive: true });
    await fs.copyFile(path.join(projectRoot, 'index.html'), path.join(outputDirectory, 'index.html'));
    await fs.cp(path.join(projectRoot, 'src'), path.join(outputDirectory, 'src'), { recursive: true });
    await fs.writeFile(
        path.join(outputDirectory, 'src', 'js', 'config', 'supabase-config.js'),
        `window.KOMPAS_SUPABASE_CONFIG = Object.freeze(${JSON.stringify(config, null, 2)});\n`,
        'utf8'
    );

    console.log('Vercel static site built with Supabase public configuration.');
}

build().catch(error => {
    console.error(error.message);
    process.exitCode = 1;
});
