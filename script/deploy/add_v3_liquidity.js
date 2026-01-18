/**
 * 使用 PancakeSwap SDK 添加 V3 流动性
 * 
 * 使用方法:
 * node script/deploy/add_v3_liquidity.js
 * 
 * 需要安装依赖:
 * npm install @pancakeswap/v3-sdk @pancakeswap/sdk ethers
 */

const { ethers } = require('ethers');
const { NonfungiblePositionManager } = require('@pancakeswap/v3-sdk');
const { Token, CurrencyAmount } = require('@pancakeswap/sdk');

// 配置
const RPC_URL = 'https://data-seed-prebsc-1-s1.binance.org:8545/';
const PRIVATE_KEY = process.env.PRIVATE_KEY_HEX || '0x...'; // 从环境变量读取
const EPH_TOKEN = '0x19998e603d24C1597C6c6178a380e36Da2302c00';
const USDT_TOKEN = '0x386D92d94C3a2Ae4BFe04eD06cC51C08a2e7Bc62';
const PANCAKE_V3_NPM = '0x46A15B0b27311cedF172AB29E4f4766fbE7F4364'; // BSC Testnet

async function addLiquidity() {
    try {
        // 连接钱包
        const provider = new ethers.providers.JsonRpcProvider(RPC_URL);
        const wallet = new ethers.Wallet(PRIVATE_KEY, provider);
        
        console.log('Wallet:', wallet.address);
        
        // 创建代币实例
        const ephToken = new Token(97, EPH_TOKEN, 18, 'EPH', 'EPH Token');
        const usdtToken = new Token(97, USDT_TOKEN, 18, 'USDT', 'Tether USD');
        
        // 确定 token0 和 token1
        const token0 = ephToken.sortsBefore(usdtToken) ? ephToken : usdtToken;
        const token1 = ephToken.sortsBefore(usdtToken) ? usdtToken : ephToken;
        
        console.log('Token0:', token0.symbol, token0.address);
        console.log('Token1:', token1.symbol, token1.address);
        
        // 创建 NPM 实例
        const npm = new ethers.Contract(
            PANCAKE_V3_NPM,
            [
                'function mint((address,address,uint24,int24,int24,uint256,uint256,uint256,uint256,address,uint256)) external payable returns (uint256 tokenId, uint128 liquidity, uint256 amount0, uint256 amount1)'
            ],
            wallet
        );
        
        // 准备参数
        const fee = 2500; // 0.25%
        const tickLower = -887220; // 全范围
        const tickUpper = 887220;  // 全范围
        const amount0Desired = ethers.utils.parseUnits('1000', 18);
        const amount1Desired = ethers.utils.parseUnits('100', 18);
        const amount0Min = 0;
        const amount1Min = 0;
        const recipient = wallet.address;
        const deadline = Math.floor(Date.now() / 1000) + 60 * 60; // 1 hour
        
        const params = {
            token0: token0.address,
            token1: token1.address,
            fee: fee,
            tickLower: tickLower,
            tickUpper: tickUpper,
            amount0Desired: amount0Desired,
            amount1Desired: amount1Desired,
            amount0Min: amount0Min,
            amount1Min: amount1Min,
            recipient: recipient,
            deadline: deadline
        };
        
        console.log('\nMint params:');
        console.log(JSON.stringify(params, null, 2));
        
        // 授权代币
        console.log('\nApproving tokens...');
        const ephContract = new ethers.Contract(EPH_TOKEN, ['function approve(address,uint256)'], wallet);
        const usdtContract = new ethers.Contract(USDT_TOKEN, ['function approve(address,uint256)'], wallet);
        
        await ephContract.approve(PANCAKE_V3_NPM, ethers.constants.MaxUint256);
        await usdtContract.approve(PANCAKE_V3_NPM, ethers.constants.MaxUint256);
        console.log('Approval done');
        
        // 调用 mint
        console.log('\nCalling mint...');
        const tx = await npm.mint(params, { gasPrice: ethers.utils.parseUnits('2', 'gwei') });
        console.log('Transaction hash:', tx.hash);
        
        const receipt = await tx.wait();
        console.log('Transaction confirmed in block:', receipt.blockNumber);
        
        // 解析事件
        const mintEvent = receipt.events?.find(e => e.event === 'IncreaseLiquidity');
        if (mintEvent) {
            console.log('Liquidity added successfully!');
            console.log('Token ID:', mintEvent.args.tokenId.toString());
        }
        
    } catch (error) {
        console.error('Error:', error.message);
        if (error.data) {
            console.error('Error data:', error.data);
        }
        if (error.reason) {
            console.error('Error reason:', error.reason);
        }
    }
}

if (require.main === module) {
    addLiquidity();
}

module.exports = { addLiquidity };

