// SPDX-License-Identifier: MIT
pragma solidity ^0.8.27;

/**
 * @title IUserWallet
 * @notice UserWallet 接口定义
 */
interface IUserWallet {
    /// ===========================================
    /// 事件
    /// ===========================================
    
    event Initialized(address indexed owner);
    event AuthorizedContractAdded(address indexed contractAddress);
    event AuthorizedContractRemoved(address indexed contractAddress);
    event DAPPSourceLCVReceived(address indexed from, uint256 amount, uint256 costBasis);
    event OtherSourceLCVReceived(address indexed from, uint256 amount);
    event ProfitTaxPaid(uint256 amount, uint256 profit);
    
    /// ===========================================
    /// 初始化
    /// ===========================================
    
    function initialize(address _owner) external;
    
    /// ===========================================
    /// 余额查询
    /// ===========================================
    
    function balanceOfEPH() external view returns (uint256);
    function balanceOfLCV() external view returns (uint256);
    function balanceOfDAPPSourceLCV() external view returns (uint256);
    function getInternalInterestUBalance() external view returns (uint256);
    
    /// ===========================================
    /// 授权管理
    /// ===========================================
    
    function addAuthorizedContract(address contractAddress) external;
    function removeAuthorizedContract(address contractAddress) external;
    function isAuthorizedContract(address contractAddress) external view returns (bool);
    /// @notice ✅ 用户自助授权系统合约（白名单由 InteractionContract 管控）
    function setAuthorizedSystemContract(address contractAddress, bool enabled) external;
    
    /// ===========================================
    /// 资金操作
    /// ===========================================
    
    function depositEPH(uint256 amount) external;
    function withdrawEPH(uint256 amount, address to) external;
    function depositLCV(uint256 amount, bool isDAPPSource, uint256 costBasis) external;
    function withdrawLCV(uint256 amount, address to) external;
    
    /// ===========================================
    /// 内部余额（USDT计价）
    /// ===========================================
    
    function addInternalInterestU(uint256 amount) external;
    function deductInternalInterestU(uint256 amount) external;
    
    /// ===========================================
    /// 所有权
    /// ===========================================
    
    function owner() external view returns (address);
    function transferOwnership(address newOwner) external;
}

